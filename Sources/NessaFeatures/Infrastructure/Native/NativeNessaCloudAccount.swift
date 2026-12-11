import Foundation
import NessaNative
import Security

/// The native core's Nessa Cloud account (`NativeNessaCloud`), kept in one
/// Keychain item, signing in through the same system sheet organizations
/// use. Every native call blocks on the network or the person, so each runs
/// on a queue of its own, never on the caller's executor.
public actor NativeNessaCloudAccount: NessaCloudAccountPort {
  private let keychain: KeychainCloudAccount
  private let configJson: String?
  private var cloud: NativeNessaCloud?
  /// The verified gateways the last listing returned, by `CloudMac.id`: the
  /// introduction needs the native record, which never leaves this adapter.
  private var listed: [String: NativeCloudGateway] = [:]

  public init(configJson: String? = nil) {
    self.init(keychain: KeychainCloudAccount(), configJson: configJson)
  }
  init(keychain: KeychainCloudAccount, configJson: String?) {
    self.keychain = keychain
    self.configJson = configJson
  }

  public func account() async throws -> CloudAccount? {
    let cloud = try await native()
    return try await Self.blocking { try cloud.account().map(Self.account) }
  }

  public func signIn(deviceName: String) async throws -> CloudAccount {
    let cloud = try await native()
    return try await Self.blocking {
      Self.account(
        try cloud.signIn(browser: WebSignInSheet(), deviceName: deviceName, provider: nil))
    }
  }

  public func signOut() async throws {
    let cloud = try await native()
    listed = [:]
    try await Self.blocking { try cloud.signOut() }
  }

  public func macs() async throws -> [CloudMac] {
    let cloud = try await native()
    let gateways = try await Self.blocking { try cloud.gateways() }
    var listed: [String: NativeCloudGateway] = [:]
    var macs: [CloudMac] = []
    for gateway in gateways {
      let mac = Self.mac(gateway)
      guard listed[mac.id] == nil else { continue }
      listed[mac.id] = gateway
      macs.append(mac)
    }
    self.listed = listed
    return macs.sorted { $0.updatedAtMs > $1.updatedAtMs }
  }

  public func introduce(_ mac: CloudMac, deviceName: String, on session: any RetainedSession)
    async throws -> CloudIntroduction
  {
    // Only a session the native factory opened can carry the introduction.
    guard let session = session as? any NativeIntroducing else { throw NessaCloudFailure.other }
    if listed[mac.id] == nil { _ = try await macs() }
    guard let gateway = listed[mac.id] else { throw NessaCloudFailure.other }
    let cloud = try await native()
    return try await session.introduce(cloud: cloud, gateway: gateway, deviceName: deviceName)
  }

  /// The native account, made once, off this actor's caller.
  private func native() async throws -> NativeNessaCloud {
    if let cloud { return cloud }
    let (keychain, configJson) = (keychain, configJson)
    let made = try await Self.blocking {
      try NativeNessaCloud(keychain: keychain, configJson: configJson)
    }
    if let cloud { return cloud }
    cloud = made
    return made
  }

  /// Run `call` on a queue of its own, with the native failure reworded.
  private static func blocking<Value: Sendable>(_ call: @escaping @Sendable () throws -> Value)
    async throws -> Value
  {
    do {
      return try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
          continuation.resume(with: Result { try call() })
        }
      }
    } catch let error as NativeCloudError {
      throw failure(error)
    }
  }

  static func failure(_ error: NativeCloudError) -> NessaCloudFailure {
    switch error {
    case .NotFinished, .Superseded: .notFinished
    case .SignedOut, .Expired: .signedOut
    case .Unreachable, .RateLimited, .Unavailable: .unreachable
    case .Refused: .refused
    case .Store: .storage
    case .InvalidAnswer: .other
    }
  }

  static func account(_ native: NativeCloudAccount) -> CloudAccount {
    CloudAccount(
      userId: native.userId, email: native.email, username: native.username,
      expired: native.expired)
  }

  static func mac(_ gateway: NativeCloudGateway) -> CloudMac {
    CloudMac(
      id: gateway.nativeKey().map { String(format: "%02x", $0) }.joined(),
      name: gateway.name(), platform: gateway.platform(),
      relay: gateway.relay().flatMap { $0.isEmpty ? nil : $0 },
      updatedAtMs: Double(gateway.updatedAtS()) * 1_000)
  }
}

/// The Nessa Cloud account's one Keychain item, readable on this device
/// only while it is unlocked, as the native core asks (nothing in the
/// background lists Macs; reconnecting uses the paired Mac's own record),
/// and never synced or backed up to another device.
final class KeychainCloudAccount: NativeCloudKeychain, @unchecked Sendable {
  static let defaultService = "app.nessa.ios.cloud"
  private static let account = "account-v1"
  private let service: String
  init(service: String = KeychainCloudAccount.defaultService) { self.service = service }

  func load() throws -> Data? {
    var query = query()
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = result as? Data else { throw NativeCloudError.Store }
    return data
  }

  func save(bytes: Data) throws {
    let update: [String: Any] = [
      kSecValueData as String: bytes,
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    var status = SecItemUpdate(query() as CFDictionary, update as CFDictionary)
    if status == errSecItemNotFound {
      var query = query()
      query.merge(update) { _, new in new }
      status = SecItemAdd(query as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw NativeCloudError.Store }
  }

  func remove() throws {
    let status = SecItemDelete(query() as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw NativeCloudError.Store
    }
  }

  private func query() -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service, kSecAttrAccount as String: Self.account,
    ]
  }
}
