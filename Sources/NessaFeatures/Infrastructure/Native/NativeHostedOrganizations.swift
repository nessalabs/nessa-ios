import Foundation
import NessaNative
import Security

#if os(iOS)
  import AuthenticationServices
  import UIKit
#endif

/// The native core's hosted sign-in (`NativeHostedGateway`), with the
/// Keychain as its token store and the system's sign-in sheet as its way
/// back. Each call runs on a queue of its own: they block on the network and
/// on the person.
public struct NativeHostedOrganizations: HostedSigningIn, HostedProductOpening {
  public init() {}

  public func signIn(_ typed: String) async throws -> String {
    try await Self.blocking {
      let gateway = try NativeHostedGateway(typed: typed, keychain: KeychainHostedTokens())
      try gateway.signIn(browser: WebSignInSheet())
      return gateway.origin()
    }
  }
  public func signOut(_ origin: String) async throws {
    try await Self.blocking {
      try NativeHostedGateway(typed: origin, keychain: KeychainHostedTokens()).signOut()
    }
  }
  func open(_ organization: HostedOrganization, instance: String) async throws
    -> any GatewayProductExchange
  {
    let gateway = try await Self.blocking {
      try NativeHostedGateway(typed: organization.origin, keychain: KeychainHostedTokens())
    }
    let product = try await Self.worded {
      try await NativeProductWorker.openHosted(gateway, instance: instance)
    }
    return FreshHostedExchange(
      NativeHostedProductExchange(product: product), tokens: NativeHostedTokens(gateway: gateway))
  }

  /// Run `call` off the caller's thread, with the native failure reworded.
  static func blocking<Value: Sendable>(_ call: @escaping @Sendable () throws -> Value)
    async throws -> Value
  {
    try await worded {
      try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
          continuation.resume(with: Result { try call() })
        }
      }
    }
  }
  static func worded<Value>(_ call: () async throws -> Value) async throws -> Value {
    do { return try await call() } catch let error as NativeHostedError {
      throw failure(error)
    }
  }
  static func failure(_ error: NativeHostedError) -> OrganizationSignInFailure {
    switch error {
    case .InvalidAddress: .invalidAddress
    case .NotHosted, .Mismatch: .notHosted
    case .Unreachable: .unreachable
    case .Refused, .StateMismatch, .SignedOut: .refused
    case .NotFinished, .Superseded: .notFinished
    case .Store, .Session: .other
    }
  }
}

/// The session's tokens, from the native core.
struct NativeHostedTokens: HostedTokenSource {
  let gateway: NativeHostedGateway
  func refreshDueInMs() async throws -> UInt64 {
    try await Self.run { try gateway.refreshDueInMs() }
  }
  func sessionRefreshParams() async throws -> Data {
    try await Self.run { Data(try gateway.sessionRefreshParams().utf8) }
  }
  private static func run<Value: Sendable>(_ call: @escaping @Sendable () throws -> Value)
    async throws -> Value
  {
    do {
      return try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global(qos: .utility).async { continuation.resume(with: Result { try call() }) }
      }
    } catch let error as NativeHostedError {
      switch error {
      case .SignedOut, .Refused: throw HostedRefreshFailure.signedOut
      default: throw HostedRefreshFailure.unavailable
      }
    }
  }
}

/// A hosted gateway's product session: the native worker alone, with no
/// paired parent session to release.
final class NativeHostedProductExchange: GatewayProductExchange {
  private let product: NativeProductWorker
  init(product: NativeProductWorker) { self.product = product }
  func ready() async throws -> Data {
    try await NativeProductLinkFailure.worded { try await product.ready { Data(try $0.json().utf8) } }
  }
  func request(method: String, parameters: Data) async throws -> Data {
    try await NativeProductLinkFailure.worded {
      try await product.request(
        method: method, paramsJson: String(decoding: parameters, as: UTF8.self)
      ) { completion in
        switch completion.kind() {
        case .response:
          guard let json = try completion.responseJson() else { throw NessaGatewayError.invalidFrame }
          return Data(json.utf8)
        case .notDispatched, .uncertain:
          throw NativeProductDeliveryFailure(id: completion.id(), kind: completion.kind(),
            failure: completion.failure())
        }
      }
    }
  }
  func events() async throws -> [Data] {
    try await NativeProductLinkFailure.worded {
      try await product.events(timeoutMs: 1000) { try $0.framesJson().map { Data($0.utf8) } }
    }
  }
  func requestClose() { product.requestClose() }
  func close() async -> GatewayProductCloseObservation {
    requestClose()
    do {
      try await product.close()
      return .init(released: true, failure: nil)
    } catch { return .init(released: true, failure: error) }
  }
}

/// One Keychain item per gateway origin, readable on this device only while
/// it is unlocked.
final class KeychainHostedTokens: NativeHostedKeychain, @unchecked Sendable {
  private static let service = "app.nessa.ios.hosted"
  func load(origin: String) throws -> Data? {
    var query = Self.query(origin)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = result as? Data else {
      throw NativeHostedError.Store
    }
    return data
  }
  func save(origin: String, bytes: Data) throws {
    let update = [kSecValueData as String: bytes]
    var status = SecItemUpdate(Self.query(origin) as CFDictionary, update as CFDictionary)
    if status == errSecItemNotFound {
      var query = Self.query(origin)
      query[kSecValueData as String] = bytes
      query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      status = SecItemAdd(query as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw NativeHostedError.Store }
  }
  private static func query(_ origin: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service, kSecAttrAccount as String: origin,
    ]
  }
}

/// The system's web sign-in sheet, ephemeral, returning on `nessa://`. The
/// native core calls it off the main thread and waits for the answer.
final class WebSignInSheet: NSObject, NativeHostedBrowser, @unchecked Sendable {
  static let scheme = "nessa"
  func redirectUri() -> String { "\(Self.scheme)://hosted/callback" }
  func authenticate(url: String) -> String? {
    #if os(iOS)
      guard let start = URL(string: url) else { return nil }
      let finished = DispatchSemaphore(value: 0)
      let answer = Answer()
      DispatchQueue.main.async {
        // Made here, not on the native core's thread: the anchor is the main actor's.
        let anchor = MainActor.assumeIsolated { SheetAnchor() }
        let session = ASWebAuthenticationSession(url: start, callbackURLScheme: Self.scheme) {
          callback, _ in
          answer.set(callback?.absoluteString)
          finished.signal()
        }
        session.prefersEphemeralWebBrowserSession = true
        session.presentationContextProvider = anchor
        answer.hold(session, anchor)
        if !session.start() { finished.signal() }
      }
      finished.wait()
      return answer.value
    #else
      _ = url
      return nil
    #endif
  }
}

#if os(iOS)
  /// The sheet's answer, written once from the sheet's completion.
  private final class Answer: @unchecked Sendable {
    private let lock = NSLock()
    private var answer: String?
    /// The sheet and its anchor, kept until it answers: the session holds
    /// its anchor weakly, and nothing else holds the session.
    private var held: [AnyObject] = []
    var value: String? { lock.withLock { answer } }
    func set(_ value: String?) {
      lock.withLock {
        answer = value
        held = []
      }
    }
    func hold(_ objects: AnyObject...) { lock.withLock { held = objects } }
  }

  /// The window the sheet is shown over.
  private final class SheetAnchor: NSObject, ASWebAuthenticationPresentationContextProviding,
    @unchecked Sendable
  {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession)
      -> ASPresentationAnchor
    {
      MainActor.assumeIsolated {
        UIApplication.shared.connectedScenes
          .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
      }
    }
  }
#endif
