import Testing

@testable import NessaFeatures

@Test func onlyTheNewestRowsThatFillTheScreenComeFirst() {
  #expect(OpeningTurns.undrawn(lines: []) == 0)
  #expect(OpeningTurns.undrawn(lines: [40, 40]) == 0, "a chat that may not fill the screen waits for none")
  #expect(OpeningTurns.undrawn(lines: [40, 40, 40, 40]) == 1)
  #expect(OpeningTurns.undrawn(lines: [1, 1, 500]) == 2)
  #expect(OpeningTurns.undrawn(lines: [500, 0, 1]) == 0)
}

@Test func aTurnIsAsTallAsItsWords() {
  let answer = NessaPart(
    offset: 0, kind: "text", text: "One\n\nTwo\n" + String(repeating: "a", count: 200),
    messageId: "m")
  let turn = NessaTurn(executionId: "t", userText: "Why?", status: "done", error: nil, parts: [answer])
  #expect(turn.leastLines == 6)
  let quiet = NessaTurn(executionId: "q", userText: "", status: "done", error: nil, parts: [])
  #expect(quiet.leastLines == 0)
}
