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

  public init?(rawValue: String) {
    let count = rawValue.utf8.count
    guard count > 0,
      count <= Self.maximumUTF8Bytes,
      !rawValue.utf8.elementsEqual(Self.reservedLocalID.utf8)
    else { return nil }
    self.rawValue = rawValue
  }

  public var description: String { rawValue }

  public static func == (lhs: GatewayID, rhs: GatewayID) -> Bool {
    lhs.rawValue.utf8.elementsEqual(rhs.rawValue.utf8)
  }

  public func hash(into hasher: inout Hasher) {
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

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(rawValue)
  }
}
