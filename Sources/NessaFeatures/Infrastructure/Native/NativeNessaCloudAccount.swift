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
  /// The computers the last listing returned, by where they are reached: the
  /// introduction needs the native record, which never leaves this adapter.
  private var listed: [CloudReach: NativeCloudComputer] = [:]

  public init(configJson: String? = nil) {
    self.init(keychain: KeychainCloudAccount(), configJson: configJson)
  }
  init(keychain: KeychainCloudAccount, configJson: String?) {
    self.keychain = keychain
    self.configJson = configJson
  }

  public func current() async throws -> CloudSignIn {
    let cloud = try await native()
    return try await Self.blocking { Self.signIn(try cloud.account()) }
  }

  public func signIn(deviceName: String) async throws {
    let cloud = try await native()
    try await Self.blocking {
      _ = try cloud.signIn(browser: WebSignInSheet(), deviceName: deviceName)
    }
  }

  public func signOut() async throws {
    let cloud = try await native()
    try await Self.blocking { try cloud.signOut() }
    listed = [:]
  }

  public func person() async throws -> CloudAccount {
    let cloud = try await native()
    let (account, person) = try await Self.blocking { try Self.asked(cloud) { try cloud.person() } }
    return CloudAccount(id: account, name: person.name, email: person.email)
  }

  public func devices() async throws -> CloudDeviceList {
    let cloud = try await native()
    let (account, answer) = try await Self.blocking {
      try Self.asked(cloud) { try cloud.devices() }
    }
    var listed: [CloudReach: NativeCloudComputer] = [:]
    let devices = answer.map { one in
      let device = Self.device(one)
      if let reach = device.reach { listed[reach] = one.computer }
      return device
    }
    self.listed = listed
    return CloudDeviceList(accountID: account, devices: devices)
  }

  public func remove(_ device: CloudDevice) async throws {
    let cloud = try await native()
    try await Self.blocking { try cloud.removeDevice(signIn: device.id) }
  }

  public func introduce(_ mac: CloudMac, deviceName: String, on session: any RetainedSession)
    async throws -> CloudIntroduction
  {
    // Only a session the native factory opened can carry the introduction.
    guard let session = session as? any NativeIntroducing else { throw NessaCloudFailure.other }
    let reach = CloudReach(nativeKey: mac.id, relay: mac.relay)
    if listed[reach] == nil { _ = try await devices() }
    guard let computer = listed[reach] else { throw NessaCloudFailure.other }
    let cloud = try await native()
    return try await session.introduce(cloud: cloud, computer: computer, deviceName: deviceName)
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

  /// `call`'s answer with the account it is for. The native answer names none:
  /// it is this one's only when the phone was signed in to it before and
  /// after. Without a sign-in, `call` itself says why there is none.
  private static func asked<Value>(_ cloud: NativeNessaCloud, _ call: () throws -> Value) throws
    -> (String, Value)
  {
    let before = try cloud.account()
    let answer = try call()
    guard case .signedIn(let account) = before, try cloud.account() == before else {
      throw NessaCloudFailure.notFinished
    }
    return (account, answer)
  }

  static func failure(_ error: NativeCloudError) -> NessaCloudFailure {
    switch error {
    case .NotFinished, .Superseded: .notFinished
    case .SignedOut: .signedOut
    case .EndedElsewhere: .endedElsewhere
    case .TooLate: .tooLate
    case .Unreachable, .RateLimited, .Unavailable: .unreachable
    case .Refused: .refused
    case .ClockOff: .clockOff
    case .Store: .storage
    case .InvalidAnswer: .other
    }
  }

  static func signIn(_ native: NativeCloudAccount) -> CloudSignIn {
    switch native {
    case .signedOut: .signedOut
    case .signedIn(let account): .signedIn(accountID: account)
    case .endedElsewhere: .endedElsewhere
    }
  }

  static func device(_ native: NativeCloudDevice) -> CloudDevice {
    CloudDevice(
      id: native.signIn, kind: kind(native.kind), name: native.name,
      isThisPhone: native.isThisPhone, signedInAtMs: Double(native.signedInAtMs),
      seenAtMs: Double(native.seenAtMs),
      reach: native.computer.map { computer in
        CloudReach(
          nativeKey: computer.nativeKey().map { String(format: "%02x", $0) }.joined(),
          relay: computer.relay())
      })
  }

  private static func kind(_ native: NativeCloudDeviceKind) -> CloudDevice.Kind {
    switch native {
    case .computer: .computer
    case .phone: .phone
    case .browser: .browser
    }
  }
}

/// The Nessa Cloud account's one Keychain item, readable on this device
/// only while it is unlocked, as the native core asks (nothing in the
/// background asks Nessa Cloud; reconnecting uses the paired Mac's own record),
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

  private func query() -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service, kSecAttrAccount as String: Self.account,
    ]
  }
}
