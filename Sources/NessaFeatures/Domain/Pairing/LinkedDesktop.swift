import Foundation

/// A desktop gateway heard on the local network, announcing that it takes
/// pairings (`_nessa-link._tcp`). The announcement grants nothing: the code
/// and the owner's approval on the desktop still decide.
public struct FoundGateway: Equatable, Hashable, Sendable, Identifiable {
  /// What the desktop calls itself: the machine's name.
  public let name: String
  /// The gateway's public id, from the announcement's `gw` value.
  public let gateway: String
  /// The native listener, numeric (`192.168.1.20:47650`): the native opener
  /// looks up no host names.
  public let address: String
  public var id: String { gateway + "@" + address }
  public init(name: String, gateway: String, address: String) {
    self.name = name
    self.gateway = gateway
    self.address = address
  }
}

/// A desktop this phone paired with by its code. The phone reads the chats
/// the desktop shares with it; the gateway checks that access on every read,
/// so this record is where to read, never permission to.
public struct LinkedDesktop: Codable, Equatable, Sendable, Identifiable {
  public let id: UUID
  public let name: String
  /// Legacy gateway identifier: holds either the Bonjour audience id or the
  /// account directory's native key depending on how the Mac was paired. New
  /// code must not dedupe on this field; use `gatewayID`, `nativeKey`, or
  /// `audience` instead.
  public let gateway: String
  public let address: String
  /// The native receiver the enrollment issued; reads are scoped to it.
  public let receiver: String
  public let linkedAtMs: UInt64
  /// The desktop's web tunnel (`https://host`) as it last named it
  /// (`gateway.getReach`), or nil. When `address` does not answer, as away from
  /// the desktop's network, the phone dials this instead; the pinned key
  /// still decides it is the same desktop.
  public let tunnel: String?
  /// The relay (`host:port`) the desktop last said it serves (`gateway.getReach`),
  /// or nil when it named none. When `address` does not answer, product
  /// sessions and reads go through it; the pinned key still decides it is
  /// the same desktop. The phone dials no relay the desktop did not name.
  public let relay: String?
  /// The short fingerprint of this phone's key the Mac's owner compared when
  /// approving it, when pairing heard one. Shown only, never checked.
  public let fingerprint: String?
  /// The gateway's stable identity (`ConnectionReady.gatewayId`), learned
  /// at the product session handshake.
  public let gatewayID: String?
  /// The Mac's native key hex (`CloudMac.id`), set when introduced through
  /// the Nessa account directory.
  public let nativeKey: String?
  /// The gateway's public audience id (`gw=` in Bonjour announcements), when
  /// paired on the local network.
  public let audience: String?
  public init(
    id: UUID, name: String, gateway: String, address: String, receiver: String,
    linkedAtMs: UInt64, tunnel: String? = nil, relay: String? = nil, fingerprint: String? = nil,
    gatewayID: String? = nil, nativeKey: String? = nil, audience: String? = nil
  ) {
    self.id = id
    self.name = name
    self.gateway = gateway
    self.address = address
    self.receiver = receiver
    self.linkedAtMs = linkedAtMs
    self.tunnel = tunnel
    self.relay = relay
    self.fingerprint = fingerprint
    self.gatewayID = gatewayID
    self.nativeKey = nativeKey
    self.audience = audience
  }
  /// The longest tunnel origin kept, as the gateway bounds it.
  public static let maximumTunnelBytes = 270
  /// Whether `origin` is one a phone dials: `https://host[:port]`, nothing
  /// after it, within `maximumTunnelBytes`.
  public static func isTunnelOrigin(_ origin: String) -> Bool {
    guard origin.utf8.count <= maximumTunnelBytes, origin.allSatisfy(\.isASCII),
      let parts = URLComponents(string: origin), parts.scheme == "https",
      let host = parts.host, !host.isEmpty
    else { return false }
    return parts.path.isEmpty && parts.query == nil && parts.fragment == nil
      && parts.user == nil && parts.password == nil
  }
  /// This desktop, reached through `tunnel` and `relay` when its address does
  /// not answer.
  public func reaching(tunnel: String?, relay: String?) -> LinkedDesktop {
    LinkedDesktop(
      id: id, name: name, gateway: gateway, address: address, receiver: receiver,
      linkedAtMs: linkedAtMs, tunnel: tunnel, relay: relay, fingerprint: fingerprint,
      gatewayID: gatewayID, nativeKey: nativeKey, audience: audience)
  }
  /// This desktop with `gatewayID` learned from the product session handshake.
  public func binding(gatewayID: String) -> LinkedDesktop {
    LinkedDesktop(
      id: id, name: name, gateway: gateway, address: address, receiver: receiver,
      linkedAtMs: linkedAtMs, tunnel: tunnel, relay: relay, fingerprint: fingerprint,
      gatewayID: gatewayID, nativeKey: nativeKey, audience: audience)
  }
  /// This desktop with an updated address and/or relay; nil parameters keep
  /// the existing value.
  public func updating(address: String?, relay: String?) -> LinkedDesktop {
    LinkedDesktop(
      id: id, name: name, gateway: gateway, address: address ?? self.address, receiver: receiver,
      linkedAtMs: linkedAtMs, tunnel: tunnel, relay: relay ?? self.relay, fingerprint: fingerprint,
      gatewayID: gatewayID, nativeKey: nativeKey, audience: audience)
  }
  /// This desktop as a `gateway.getReach` answer leaves it: an answer with no
  /// tunnel keeps the last one, since the desktop names none while its tunnel
  /// is starting; the relay is the one the answer names, except that a desktop
  /// with no address (one the Nessa account introduced) keeps its last relay,
  /// its only way in, when the answer names none.
  public func learning(_ reach: DesktopReach) -> LinkedDesktop {
    reaching(tunnel: reach.tunnel ?? tunnel, relay: reach.relay ?? (address.isEmpty ? relay : nil))
  }
  /// Where this desktop's native state lives under the trusted root.
  public var nativeDirectoryComponents: [String] {
    LinkedDesktop.directoryComponents(for: id)
  }
  public static func directoryComponents(for id: UUID) -> [String] {
    ["LinkedDesktops", id.uuidString.lowercased()]
  }
}

/// What a desktop's `gateway.getReach` answer says about reaching it away from
/// its network: its web tunnel, when it named an `https` origin, and the
/// relay it serves, when it named one.
public struct DesktopReach: Equatable, Sendable {
  public let tunnel: String?
  public let relay: String?
  public init(tunnel: String?, relay: String?) {
    self.tunnel = tunnel
    self.relay = relay
  }
}

/// Why pairing with a desktop stopped, in the terms the phone can say.
public enum DesktopLinkFailure: Error, Equatable, Sendable {
  /// No desktop answered on this network.
  case noDesktop
  /// The desktop did not accept the code: mistyped, misread, or already used.
  case wrongCode
  /// The desktop runs a version of Nessa whose answer this phone cannot read.
  case versionsDiffer
  /// The code ran out before it was used or approved.
  case expired
  /// The owner denied this phone on the desktop.
  case denied
  /// The code was cancelled on the desktop.
  case cancelled
  /// The desktop could not be reached at its address or through the relay.
  case unreachable
  /// The relay says the desktop is not connected right now: asleep, quit, or offline.
  case away
  /// This phone could not keep what pairing needs.
  case storage
  /// The Mac turned down this account's phone.
  case introductionRefused(IntroductionRefusal)
  /// The Nessa account is signed out on this phone: sign in again.
  case signedOut
  /// Nessa Cloud did not answer, or asked the phone to wait.
  case cloudUnavailable
  /// This phone's clock is wrong, so Nessa Cloud takes nothing it signs.
  case clockOff
  /// Anything else; the detail is for diagnostics, not for the person.
  case other(String)

  static let versionsDifferSentence =
    "This phone and your Mac have different versions of Nessa. Update both, then try again."
}

/// Where pairing with a desktop stands.
public enum DesktopLinkPhase: Equatable, Sendable {
  case idle
  /// Looking for desktops on this network.
  case finding
  /// More than one desktop answered: the person picks.
  case choosing([FoundGateway])
  /// Proving the code to the desktop.
  case enrolling(FoundGateway)
  /// The code was accepted; the desktop's owner approves this phone there.
  case approving(FoundGateway)
  /// Introducing this phone to a Mac the person's account lists.
  case introducing(FoundGateway)
  /// The Mac took the introduction; its owner compares `fingerprint` with
  /// the one the Mac shows, then approves this phone there.
  case confirming(FoundGateway, fingerprint: String?)
  case linked(LinkedDesktop)
  case failed(DesktopLinkFailure)
}
