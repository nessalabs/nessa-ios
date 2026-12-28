import Foundation
import Testing

@testable import NessaFeatures

/// A text checked against the pattern beside it, as the gateway's schema would.
private struct Patterned: Decodable {
  private enum Keys: String, CodingKey { case pattern, text }
  init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: Keys.self)
    let rule = GatewayWireRule.constrainedText(
      minimum: 0, maximum: nil, bytes: nil, allowed: nil,
      pattern: try values.decode(String.self, forKey: .pattern))
    try rule.validate(values.superDecoder(forKey: .text))
  }
}

@Test(arguments: [
  ("^/", "/", true), ("^/", "/save?now=1", true), ("^/", "save", false), ("^/", "a/b", false),
  ("^[a-f]+$", "abc", true), ("^[a-f]+$", "abcx", false), ("^[a-f]+$", "abc\n", false),
])
func aPatternSaysOnlyWhatItSays(pattern: String, text: String, fits: Bool) throws {
  let data = try JSONEncoder().encode(["pattern": pattern, "text": text])
  if fits {
    _ = try JSONDecoder().decode(Patterned.self, from: data)
  } else {
    #expect(throws: (any Error).self) { try JSONDecoder().decode(Patterned.self, from: data) }
  }
}
