import Foundation

/// The Nessa account this phone is signed in to. Signing in lets the phone
/// find the person's computers; each computer still approves the phone itself.
public struct CloudAccount: Equatable, Sendable {
  /// The account's id. Never shown.
  public let id: String
  /// The name the person gave, when they gave one.
  public let name: String?
  /// An address the person proved is theirs, when there is one.
  public let email: String?
  public init(id: String, name: String? = nil, email: String? = nil) {
    self.id = id
    self.name = name
    self.email = email
  }
  /// What the person recognises the account by.
  public var displayName: String { Self.first(email, name) ?? Self.unnamed }
  /// The short name the person goes by: their name, else the email's local part.
  public var shortName: String {
    Self.first(name, email?.split(separator: "@").first.map(String.init)) ?? Self.unnamed
  }
  /// Whether there is a name or an email to show at all.
  public var isNamed: Bool { Self.first(name, email) != nil }

  private static let unnamed = "Nessa account"
  private static func first(_ names: String?...) -> String? {
    names.lazy.compactMap { $0 }.first { !$0.isEmpty }
  }
}

/// Whether this phone is signed in to Nessa, as this phone keeps it.
public enum CloudSignIn: Equatable, Sendable {
  case signedOut
  case signedIn(accountID: String)
  /// Signed out by somebody other than this phone: removed on another device,
  /// or not used for 90 days. Stays until the next sign-in or sign-out here.
  case endedElsewhere
}

/// One device the person is signed in on.
public struct CloudDevice: Equatable, Sendable, Identifiable {
  public enum Kind: Equatable, Sendable {
    /// A computer, also a server of the person's own.
    case computer
    case phone
    case browser
  }
  /// The device's sign-in, which removing it names. A later sign-in on the
  /// same device has another.
  public let id: String
  public let kind: Kind
  public let name: String
  public let isThisPhone: Bool
  /// When this sign-in was made, in milliseconds since 1970.
  public let signedInAtMs: Double
  /// When it was last used, in milliseconds since 1970. Nessa Cloud keeps
  /// only the hour.
  public let seenAtMs: Double
  /// How a computer is reached, checked by the native core against the
  /// computer's own signature. None for a computer that did not say.
  public let reach: CloudReach?
  public init(
    id: String, kind: Kind, name: String, isThisPhone: Bool = false,
    signedInAtMs: Double = 0, seenAtMs: Double, reach: CloudReach? = nil
  ) {
    self.id = id
    self.kind = kind
    self.name = name
    self.isThisPhone = isThisPhone
    self.signedInAtMs = signedInAtMs
    self.seenAtMs = seenAtMs
    self.reach = reach
  }
  /// The computer as pairing knows it, when this phone can reach it.
  public var mac: CloudMac? {
    guard kind == .computer, let reach else { return nil }
    return CloudMac(id: reach.nativeKey, name: name, relay: reach.relay, seenAtMs: seenAtMs)
  }
  /// The computers in `devices` this phone can reach, the one used last first.
  /// A computer that made a new device id is listed twice until the earlier
  /// sign-in ends: its latest sign-in counts.
  public static func macs(in devices: [CloudDevice]) -> [CloudMac] {
    var known: Set<CloudMac.ID> = []
    return devices.sorted { $0.signedInAtMs > $1.signedInAtMs }
      .compactMap(\.mac)
      .filter { known.insert($0.id).inserted }
      .sorted { $0.seenAtMs > $1.seenAtMs }
  }
}

/// The devices of one account, as Nessa Cloud listed them.
public struct CloudDeviceList: Equatable, Sendable {
  public let accountID: String
  public let devices: [CloudDevice]
  public init(accountID: String, devices: [CloudDevice]) {
    self.accountID = accountID
    self.devices = devices
  }
}

/// Where a computer said it is reached.
public struct CloudReach: Equatable, Hashable, Sendable {
  /// The computer's native key, hex: the pinned identity the phone dials.
  public let nativeKey: String
  /// The relay (`host:port`) it is reached through.
  public let relay: String
  public init(nativeKey: String, relay: String) {
    self.nativeKey = nativeKey
    self.relay = relay
  }
}

/// A computer the person's account lists and this phone can reach. Listing
/// grants nothing: introducing this phone still needs approval on it.
public struct CloudMac: Equatable, Hashable, Sendable, Identifiable {
  /// The computer's native key, hex: the pinned identity the phone dials.
  public let id: String
  public let name: String
  /// The relay (`host:port`) it is reached through.
  public let relay: String
  /// When it was last used, in milliseconds since 1970, to the hour.
  public let seenAtMs: Double
  public init(id: String, name: String, relay: String, seenAtMs: Double) {
    self.id = id
    self.name = name
    self.relay = relay
    self.seenAtMs = seenAtMs
  }
  /// The computer as pairing addresses it: known only through its relay, so
  /// with no network address.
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
