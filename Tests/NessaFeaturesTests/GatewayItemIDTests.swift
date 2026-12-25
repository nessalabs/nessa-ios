import Foundation
import Testing

@testable import NessaFeatures

@Suite struct GatewayItemIDTests {
  @Test func gatewayIDValidatesUTF8BoundsAndRejectsReservedLocal() {
    #expect(GatewayID(rawValue: "") == nil)
    #expect(GatewayID(rawValue: "local") == nil)
    #expect(GatewayID(rawValue: "Local") != nil)

    let maxASCII = String(repeating: "a", count: 256)
    #expect(GatewayID(rawValue: maxASCII)?.rawValue == maxASCII)
    #expect(GatewayID(rawValue: String(repeating: "a", count: 257)) == nil)

    // 4-byte UTF-8 scalar: 64 * 4 = 256 bytes (valid), 65 * 4 = 260 bytes (invalid).
    let maxEmoji = String(repeating: "😀", count: 64)
    #expect(GatewayID(rawValue: maxEmoji) != nil)
    let tooLongEmoji = String(repeating: "😀", count: 65)
    #expect(GatewayID(rawValue: tooLongEmoji) == nil)
  }

  @Test func gatewayIDComparesAndHashesByteWise() {
    let composed = GatewayID(rawValue: "\u{00E9}")!
    let decomposed = GatewayID(rawValue: "e\u{0301}")!
    #expect(composed != decomposed)
    let set: Set<GatewayID> = [composed, decomposed]
    #expect(set.count == 2)
    #expect(set.contains(composed))
    #expect(set.contains(decomposed))
  }

  @Test func gatewayIDCodableRoundTripsAndRejectsInvalid() throws {
    let id = GatewayID(rawValue: "gw-studio-1")!
    let data = try JSONEncoder().encode(id)
    let decoded = try JSONDecoder().decode(GatewayID.self, from: data)
    #expect(decoded == id)

    let emptyJSON = Data("\"\"".utf8)
    #expect(throws: DecodingError.self) {
      _ = try JSONDecoder().decode(GatewayID.self, from: emptyJSON)
    }

    let localJSON = Data("\"local\"".utf8)
    #expect(throws: DecodingError.self) {
      _ = try JSONDecoder().decode(GatewayID.self, from: localJSON)
    }
  }

  @Test func encodeIDAndDecodeIDMatchDesktopVectors() {
    // Cross-checked against desktop's src/desktop/model/id-encoding.test.ts.
    let vectors: [(raw: String, encoded: String)] = [
      ("Session-1._~", "Session-1._~"),
      ("a:b", "a%003Ab"),
      ("%", "%0025"),
      ("\u{00E9}", "%00E9"),
      ("e\u{0301}", "e%0301"),
      ("😀", "%D83D%DE00"),
      ("", ""),
    ]

    for (raw, expected) in vectors {
      #expect(GatewayItemID.encodeID(raw) == expected)
      let decoded = GatewayItemID.decodeID(expected)
      #expect(decoded != nil)
      #expect(decoded?.utf8.elementsEqual(raw.utf8) == true)
    }

    let rejected = [
      "%0041", // "A" is unreserved and must not be escaped
      "%00e9", // lowercase hex digits
      "%E9", // two digits instead of four
      "%",
      "a:b",
      "a b",
      "%D800", // lone high surrogate
      "%DFFF", // lone low surrogate
      "%D83D", // unpaired high surrogate
      "%D83D%0041", // high surrogate not followed by low surrogate
    ]
    for candidate in rejected {
      #expect(GatewayItemID.decodeID(candidate) == nil, "Expected decodeID to reject: \(candidate)")
    }
  }

  @Test func gatewayItemIDRoundTripsPlainAndEscapedTokens() {
    let cases: [(String, String, String)] = [
      ("studio", "conv-1", "gw:studio:conv-1"),
      ("gw:with:colons", "raw:id:1", "gw:gw%003Awith%003Acolons:raw%003Aid%003A1"),
      ("100%mac", "a%b:c%3A%25", "gw:100%0025mac:a%0025b%003Ac%00253A%002525"),
      ("studio", "", "gw:studio:"),
      ("mac-\u{00E9}", "chat-😀", "gw:mac-%00E9:chat-%D83D%DE00"),
    ]

    for (rawGateway, rawID, expectedToken) in cases {
      let gateway = GatewayID(rawValue: rawGateway)!
      let itemID = GatewayItemID(gateway: gateway, raw: rawID)
      #expect(itemID.token == expectedToken)
      let parsed = GatewayItemID(token: expectedToken)
      #expect(parsed == itemID)
      #expect(parsed?.gateway == gateway)
      #expect(parsed?.raw.utf8.elementsEqual(rawID.utf8) == true)
    }
  }

  @Test func gatewayItemIDRoundTripsGraphemeBoundaryEdgeCases() {
    let cases: [(String, String, String)] = [
      ("studio", "\u{0301}x", "gw:studio:%0301x"),
      ("studio", "\u{FE0F}", "gw:studio:%FE0F"),
      ("mac\u{0600}", "conv-1", "gw:mac%0600:conv-1"),
      ("gw:\u{0301}", "raw%\u{0301}", "gw:gw%003A%0301:raw%0025%0301"),
    ]

    for (rawGateway, rawID, expectedToken) in cases {
      let gateway = GatewayID(rawValue: rawGateway)!
      let itemID = GatewayItemID(gateway: gateway, raw: rawID)
      #expect(itemID.token == expectedToken)
      let parsed = GatewayItemID(token: expectedToken)
      #expect(parsed == itemID)
      #expect(parsed?.gateway.rawValue.utf8.elementsEqual(rawGateway.utf8) == true)
      #expect(parsed?.raw.utf8.elementsEqual(rawID.utf8) == true)
    }

    // Unencoded combining marks next to ':' must be rejected, not merged into graphemes.
    #expect(GatewayItemID(token: "gw:\u{0301}x:conv") == nil)
    #expect(GatewayItemID(token: "gw:studio:\u{0301}x") == nil)
  }

  @Test func gatewayItemIDRawComparesAndHashesByteWise() {
    let studio = GatewayID(rawValue: "studio")!
    let composed = GatewayItemID(gateway: studio, raw: "\u{00E9}")
    let decomposed = GatewayItemID(gateway: studio, raw: "e\u{0301}")

    #expect(composed != decomposed)
    #expect(composed.token == "gw:studio:%00E9")
    #expect(decomposed.token == "gw:studio:e%0301")

    let set: Set<GatewayItemID> = [composed, decomposed]
    #expect(set.count == 2)
    #expect(set.contains(composed))
    #expect(set.contains(decomposed))
    #expect(GatewayItemID(token: composed.token) == composed)
    #expect(GatewayItemID(token: decomposed.token) == decomposed)
  }

  @Test func gatewayItemIDRejectsMalformedAndEmptyGatewayTokens() {
    let invalid = [
      "",
      "studio:conv-1",
      "gw:",
      "gw:studio",
      "gw::conv-1",
      "gw:local:conv-1",
      "gw:studio:a:b",
      "gw:studio%003:conv-1",
      "gw:studio%003a:conv-1",
      "gw:studio%3A:conv-1",
      "gw:studio%0041:conv-1",
      "gw:studio:raw%GGGG",
      "gw:studio:raw%",
      "gw:studio:%D800",
      "gw:\(String(repeating: "a", count: 257)):conv-1",
    ]

    for token in invalid {
      #expect(GatewayItemID(token: token) == nil, "Expected invalid token to be rejected: \(token)")
    }
  }

  @Test func gatewayItemWrapsIdentifiableValuesWithoutCollision() {
    let studio = GatewayID(rawValue: "studio")!
    let laptop = GatewayID(rawValue: "laptop")!
    let channel = NessaChannel(channelId: "default", name: "No project", folder: "/tmp")

    let itemA = GatewayItem(gateway: studio, value: channel)
    let itemB = GatewayItem(gateway: laptop, value: channel)

    #expect(itemA.id != itemB.id)
    #expect(itemA.id.token == "gw:studio:default")
    #expect(itemB.id.token == "gw:laptop:default")
  }
}
