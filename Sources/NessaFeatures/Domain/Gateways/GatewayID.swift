import Foundation

/// A gateway's stable identity, learned from the server during handshake.
///
/// Non-empty, at most 256 UTF-8 bytes (the wire bound), never equal to desktop's reserved
/// `"local"` host key, and compared byte-wise on UTF-8 bytes so opaque gateway identities
/// match their Rust owners without Unicode canonicalization.
public struct GatewayID: Hashable, Codable, Sendable, RawRepresentable, CustomStringConvertible {
  /// The wire bound for a gateway identity in UTF-8 bytes.
  public static let maximumUTF8Bytes = 256
  /// Reserved desktop local-host key (`LOCAL_GATEWAY_ID` in desktop's
  /// `src/desktop/workspace/model/gateway-id.ts`). Rejected on iOS so every qualified
  /// `GatewayItemID` token mirrors desktop's `parseRemoteQualifiedId` rule.
  public static let reservedLocalID = "local"

  public let rawValue: String
  /// Names something on this phone that has no reported identity yet (a Mac still connecting,
  /// or the session with no registered gateway), never an id a gateway reported. A stand-in
  /// never equals a reported id, even one with the same text, since a gateway may report any
  /// text at all.
  public let isStandIn: Bool

  public init?(rawValue: String) {
    let count = rawValue.utf8.count
    guard count > 0,
      count <= Self.maximumUTF8Bytes,
      !rawValue.utf8.elementsEqual(Self.reservedLocalID.utf8)
    else { return nil }
    self.rawValue = rawValue
    self.isStandIn = false
  }

  private init(standIn name: String) {
    self.rawValue = name
    self.isStandIn = true
  }

  /// A phone-local stand-in named `name`, distinct from every id a gateway can report.
  public static func standIn(_ name: String) -> GatewayID {
    GatewayID(standIn: name)
  }

  public var description: String { isStandIn ? "standIn(\(rawValue))" : rawValue }

  public static func == (lhs: GatewayID, rhs: GatewayID) -> Bool {
    lhs.isStandIn == rhs.isStandIn && lhs.rawValue.utf8.elementsEqual(rhs.rawValue.utf8)
  }

  public func hash(into hasher: inout Hasher) {
    hasher.combine(isStandIn)
    hasher.combine(rawValue.utf8.count)
    for byte in rawValue.utf8 {
      hasher.combine(byte)
    }
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    let raw = try container.decode(String.self)
    guard let id = GatewayID(rawValue: raw) else {
      throw DecodingError.dataCorruptedError(
        in: container,
        debugDescription:
          "GatewayID must be non-empty, not '\(Self.reservedLocalID)', and at most \(Self.maximumUTF8Bytes) UTF-8 bytes"
      )
    }
    self = id
  }

  /// Only reported ids are written: a stand-in read back would become a reported id.
  public func encode(to encoder: any Encoder) throws {
    guard !isStandIn else {
      throw EncodingError.invalidValue(
        self,
        EncodingError.Context(
          codingPath: encoder.codingPath,
          debugDescription: "A stand-in GatewayID names nothing a gateway reported"))
    }
    var container = encoder.singleValueContainer()
    try container.encode(rawValue)
  }
}
