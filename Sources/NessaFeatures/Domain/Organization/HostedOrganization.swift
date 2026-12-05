import Foundation

/// An organization's hosted gateway this phone signed in to with the
/// company's identity provider. The record says where to connect; the
/// sign-in itself (the provider's tokens) is kept in the Keychain by the
/// native core under the same origin, and the gateway checks it on every
/// connection.
public struct HostedOrganization: Codable, Equatable, Sendable, Identifiable {
  /// The gateway's origin, `https://host[:port]`.
  public let origin: String
  public var id: String { origin }
  /// The origin without its scheme, as a person reads it.
  public var name: String {
    origin.replacingOccurrences(of: "https://", with: "")
      .replacingOccurrences(of: "http://", with: "")
  }
  public init(origin: String) { self.origin = origin }
}
