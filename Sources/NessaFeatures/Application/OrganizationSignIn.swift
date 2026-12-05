import Foundation

/// Where the phone keeps the organization it signed in to.
public protocol HostedOrganizationStoring: Sendable {
  func load() async throws -> HostedOrganization?
  func save(_ organization: HostedOrganization) async throws
  func remove() async throws
}

/// The native sign-in to a hosted gateway. Every call may block on the
/// network or on the person in the sign-in sheet; none runs on the main actor.
public protocol HostedSigningIn: Sendable {
  /// Sign in to the gateway at `typed` and return its origin.
  func signIn(_ typed: String) async throws -> String
  /// Forget the sign-in kept for `origin`.
  func signOut(_ origin: String) async throws
}

/// Opens a product session to a hosted gateway with its kept sign-in. The
/// exchange keeps the session fresh until it closes.
public protocol HostedProductOpening: Sendable {
  func open(_ organization: HostedOrganization, instance: String) async throws
    -> any GatewayProductExchange
}

/// Why signing in to an organization did not finish, in the person's words.
public enum OrganizationSignInFailure: LocalizedError, Equatable, Sendable {
  case invalidAddress
  case notHosted
  case unreachable
  case refused
  case notFinished
  case other
  public var errorDescription: String? {
    switch self {
    case .invalidAddress: "Type your organization’s address, like https://nessa.example.com."
    case .notHosted: "That address doesn’t sign people in with an organization."
    case .unreachable: "Can’t reach your organization or its sign-in right now. Try again."
    case .refused: "Your organization’s sign-in turned this away."
    case .notFinished: "Sign-in wasn’t finished."
    case .other: "Something went wrong signing in. Try again."
    }
  }
}

/// Signing this phone in to one organization's hosted gateway, and out.
/// The record is saved only after the sign-in is kept, and removed before
/// the sign-in is forgotten, so a record never names a gateway the phone
/// cannot sign in to.
public actor OrganizationSignIn {
  private let store: any HostedOrganizationStoring
  private let signing: any HostedSigningIn
  public init(store: any HostedOrganizationStoring, signing: any HostedSigningIn) {
    self.store = store
    self.signing = signing
  }
  public func current() async throws -> HostedOrganization? { try await store.load() }
  public func signIn(_ typed: String) async throws -> HostedOrganization {
    let origin = try await signing.signIn(typed.trimmingCharacters(in: .whitespacesAndNewlines))
    let organization = HostedOrganization(origin: origin)
    try await store.save(organization)
    return organization
  }
  public func signOut() async throws {
    guard let organization = try await store.load() else { return }
    try await store.remove()
    try await signing.signOut(organization.origin)
  }
}
