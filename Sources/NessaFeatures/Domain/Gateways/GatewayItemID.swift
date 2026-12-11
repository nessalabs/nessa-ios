import Foundation

/// A gateway-qualified identifier for an item owned by one gateway (a conversation,
/// channel, decision, task, or agent).
///
/// Every item on the phone is qualified in desktop's canonical
/// `gw:<encodeId(gateway)>:<encodeId(raw)>` form (see desktop's
/// `src/desktop/model/id-encoding.ts` and `src/desktop/workspace/model/gateway-id.ts`),
/// encoding every UTF-16 code unit outside `[A-Za-z0-9\-._~]` as `%XXXX` (four uppercase
/// hex digits). Both `gateway` and `raw` are compared and hashed byte-wise on UTF-8 bytes
/// so canonically equivalent Unicode sequences never collide.
public struct GatewayItemID: Hashable, Codable, Sendable, CustomStringConvertible {
  public let gateway: GatewayID
  public let raw: String

  private static let prefixBytes: [UInt8] = [0x67, 0x77, 0x3A] // "gw:"
  private static let colonByte: UInt8 = 0x3A // ":"
  private static let percentByte: UInt8 = 0x25 // "%"
  private static let hexDigits: [UInt8] = Array("0123456789ABCDEF".utf8)

  public init(gateway: GatewayID, raw: String) {
    self.gateway = gateway
    self.raw = raw
  }

  public static func == (lhs: GatewayItemID, rhs: GatewayItemID) -> Bool {
    lhs.gateway == rhs.gateway && lhs.raw.utf8.elementsEqual(rhs.raw.utf8)
  }

  public func hash(into hasher: inout Hasher) {
    hasher.combine(gateway)
    hasher.combine(raw.utf8.count)
    for byte in raw.utf8 {
      hasher.combine(byte)
    }
  }

  /// Canonical string token: `gw:<encodeId(gateway)>:<encodeId(raw)>`. A stand-in gateway's
  /// segment starts with `!`, which `encodeId` always escapes, so its token never equals a
  /// reported gateway's and never parses back.
  public var token: String {
    let gatewayPart = Self.encodeID(gateway.rawValue)
    return "gw:\(gateway.isStandIn ? "!" : "")\(gatewayPart):\(Self.encodeID(raw))"
  }

  /// Parses a canonical `gw:<encodeId(gateway)>:<encodeId(raw)>` token, returning `nil` if
  /// the token is malformed, uses non-canonical escapes, or carries an invalid `GatewayID`
  /// (including empty or desktop's reserved `"local"` key, matching `parseRemoteQualifiedId`).
  ///
  /// Parses directly on UTF-8 bytes (never `Character` grapheme clusters) so combining
  /// marks, variation selectors, or prepend characters adjacent to `:` never corrupt framing.
  public init?(token: String) {
    let bytes = token.utf8
    guard bytes.count >= Self.prefixBytes.count,
      bytes.prefix(Self.prefixBytes.count).elementsEqual(Self.prefixBytes)
    else { return nil }

    let body = bytes.dropFirst(Self.prefixBytes.count)
    guard let firstColon = body.firstIndex(of: Self.colonByte) else { return nil }
    let afterColon = body.index(after: firstColon)
    // Reject any additional ':' separator in the remainder.
    if body[afterColon...].contains(Self.colonByte) {
      return nil
    }

    let gatewayBytes = body[..<firstColon]
    let rawBytes = body[afterColon...]
    guard let decodedGateway = Self.decodeIDBytes(gatewayBytes),
      let gateway = GatewayID(rawValue: decodedGateway),
      let decodedRaw = Self.decodeIDBytes(rawBytes)
    else { return nil }

    self.gateway = gateway
    self.raw = decodedRaw
  }

  public var description: String { token }

  /// Encodes `value` identically to desktop's `encodeId`: every UTF-16 code unit in
  /// `[A-Za-z0-9\-._~]` is written as itself, and every other UTF-16 code unit is written
  /// as `%XXXX` (four uppercase hex digits).
  public static func encodeID(_ value: String) -> String {
    var out: [UInt8] = []
    out.reserveCapacity(value.utf16.count)
    for unit in value.utf16 {
      if isUnreserved(unit) {
        out.append(UInt8(unit))
      } else {
        out.append(percentByte)
        out.append(hexDigits[Int((unit >> 12) & 0xF)])
        out.append(hexDigits[Int((unit >> 8) & 0xF)])
        out.append(hexDigits[Int((unit >> 4) & 0xF)])
        out.append(hexDigits[Int(unit & 0xF)])
      }
    }
    return String(decoding: out, as: UTF8.self)
  }

  /// Decodes a string produced by `encodeID`, returning `nil` if any byte is outside the
  /// canonical alphabet, an escape is not four uppercase hex digits, an unreserved code
  /// unit was escaped, or the decoded UTF-16 units contain an unpaired surrogate.
  public static func decodeID(_ encoded: String) -> String? {
    decodeIDBytes(encoded.utf8)
  }

  private static func isUnreserved(_ unit: UInt16) -> Bool {
    (unit >= 0x30 && unit <= 0x39) // 0-9
      || (unit >= 0x41 && unit <= 0x5A) // A-Z
      || (unit >= 0x61 && unit <= 0x7A) // a-z
      || unit == 0x2D // -
      || unit == 0x2E // .
      || unit == 0x5F // _
      || unit == 0x7E // ~
  }

  private static func hexNibble(_ byte: UInt8) -> UInt16? {
    if byte >= 0x30 && byte <= 0x39 { // 0-9
      return UInt16(byte - 0x30)
    }
    if byte >= 0x41 && byte <= 0x46 { // A-F (uppercase only)
      return UInt16(byte - 0x41 + 10)
    }
    return nil
  }

  private static func decodeIDBytes<S: Collection>(_ bytes: S) -> String? where S.Element == UInt8 {
    var units: [UInt16] = []
    units.reserveCapacity(bytes.count)
    var index = bytes.startIndex
    while index < bytes.endIndex {
      let byte = bytes[index]
      let unit = UInt16(byte)
      if isUnreserved(unit) {
        units.append(unit)
        index = bytes.index(after: index)
        continue
      }
      guard byte == percentByte else { return nil }
      let i1 = bytes.index(after: index)
      guard i1 < bytes.endIndex, let n1 = hexNibble(bytes[i1]) else { return nil }
      let i2 = bytes.index(after: i1)
      guard i2 < bytes.endIndex, let n2 = hexNibble(bytes[i2]) else { return nil }
      let i3 = bytes.index(after: i2)
      guard i3 < bytes.endIndex, let n3 = hexNibble(bytes[i3]) else { return nil }
      let i4 = bytes.index(after: i3)
      guard i4 < bytes.endIndex, let n4 = hexNibble(bytes[i4]) else { return nil }

      let escaped = (n1 << 12) | (n2 << 8) | (n3 << 4) | n4
      if isUnreserved(escaped) {
        return nil
      }
      units.append(escaped)
      index = bytes.index(after: i4)
    }

    var scalars = String.UnicodeScalarView()
    scalars.reserveCapacity(units.count)
    var pos = 0
    while pos < units.count {
      let unit = units[pos]
      if unit >= 0xD800 && unit <= 0xDBFF {
        // High surrogate: must be followed by a low surrogate.
        guard pos + 1 < units.count else { return nil }
        let low = units[pos + 1]
        guard low >= 0xDC00 && low <= 0xDFFF else { return nil }
        let codePoint = 0x10000 + ((UInt32(unit - 0xD800) << 10) | UInt32(low - 0xDC00))
        guard let scalar = UnicodeScalar(codePoint) else { return nil }
        scalars.append(scalar)
        pos += 2
      } else if unit >= 0xDC00 && unit <= 0xDFFF {
        // Unpaired low surrogate.
        return nil
      } else {
        guard let scalar = UnicodeScalar(unit) else { return nil }
        scalars.append(scalar)
        pos += 1
      }
    }
    return String(scalars)
  }
}

/// An item from a specific gateway, uniquely identifiable across merged lists.
public struct GatewayItem<Value>: Identifiable {
  public let gateway: GatewayID
  public let value: Value
  public let id: GatewayItemID

  public init(gateway: GatewayID, rawID: String, value: Value) {
    self.gateway = gateway
    self.value = value
    self.id = GatewayItemID(gateway: gateway, raw: rawID)
  }

  public init(id: GatewayItemID, value: Value) {
    self.gateway = id.gateway
    self.value = value
    self.id = id
  }

  public init(gateway: GatewayID, value: Value) where Value: Identifiable, Value.ID == String {
    self.gateway = gateway
    self.value = value
    self.id = GatewayItemID(gateway: gateway, raw: value.id)
  }
}

extension GatewayItem: Equatable where Value: Equatable {}
extension GatewayItem: Hashable where Value: Hashable {}
extension GatewayItem: Sendable where Value: Sendable {}
extension GatewayItem: Codable where Value: Codable {}
