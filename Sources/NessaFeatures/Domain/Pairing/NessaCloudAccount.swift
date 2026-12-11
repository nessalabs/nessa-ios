import Foundation

/// The Nessa account this phone is signed in to. Signing in only lets the
/// phone find the person's Macs; each Mac still approves the phone itself.
public struct CloudAccount: Equatable, Sendable {
  public let userId: String
  public let email: String?
  public let username: String?
  /// The phone's sign-in has run out: the account is kept, but listing Macs
  /// needs a new sign-in.
  public let expired: Bool
  public init(userId: String, email: String?, username: String?, expired: Bool) {
    self.userId = userId
    self.email = email
    self.username = username
    self.expired = expired
  }
  /// What the person recognises the account by.
  public var displayName: String {
    for name in [email, username] {
      if let name, !name.isEmpty { return name }
    }
    return "Nessa account"
  }
  /// The short name the person goes by: the username, else the email's local part.
  public var shortName: String {
    if let username, !username.isEmpty { return username }
    if let email, let local = email.split(separator: "@").first, !local.isEmpty {
      return String(local)
    }
    return "Nessa account"
  }
}

/// A Mac the person's account lists, verified by the native core. Listing
/// grants nothing: introducing this phone still needs approval on the Mac.
public struct CloudMac: Equatable, Hashable, Sendable, Identifiable {
  /// The Mac's native key, hex: the pinned identity the phone dials.
  public let id: String
  public let name: String
  public let platform: String
  /// The relay (`host:port`) the Mac serves, when it named one.
  public let relay: String?
  /// When the directory last heard from it, in milliseconds since 1970.
  public let updatedAtMs: Double
  public init(id: String, name: String, platform: String, relay: String?, updatedAtMs: Double) {
    self.id = id
    self.name = name
    self.platform = platform
    self.relay = relay
    self.updatedAtMs = updatedAtMs
  }
  /// The Mac as pairing addresses it: known only through its relay, so with
  /// no network address.
  public var gateway: FoundGateway { FoundGateway(name: name, gateway: id, address: "") }
}

/// Why a Mac turned down an introduction from this account's phone.
public enum IntroductionRefusal: String, Codable, Equatable, Sendable {
  /// The Mac is signed in to a different Nessa account.
  case notThisAccount
  /// The Mac cannot take introductions now.
  case unavailable
  /// The Mac is already reviewing another phone.
  case busy
  /// The Mac declined this phone a short while ago.
  case recentlyDeclined
  /// The introduction did not hold together.
  case invalid
}
