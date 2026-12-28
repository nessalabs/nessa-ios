import Foundation
import Testing

@testable import NessaFeatures

private func text(_ offset: Int, _ text: String, _ message: String = "m") -> NessaPart {
  NessaPart(offset: offset, kind: "text", text: text, messageId: message)
}
private func turn(
  _ id: String, _ words: String, _ parts: [NessaPart] = [], status: String = "completed"
) -> NessaTurn {
  NessaTurn(executionId: id, userText: words, status: status, error: nil, parts: parts)
}
private func joining(_ id: String, _ words: String, _ target: String, at offset: Int) -> NessaTurn {
  var message = turn(id, words, status: "injected")
  message.steeringTarget = target
  message.steeringOffset = offset
  return message
}
private func fold(_ turns: [NessaTurn]) -> RetryFold {
  RetryFold(turns, serverNowMs: nil, receivedAt: Date(timeIntervalSince1970: 1_000))
}
private func words(_ turns: [NessaTurn]) -> [String] {
  ConversationReplies(turns: turns, targets: [:], agentName: "A").messages.map(\.summary)
}

struct JoinedMessagesTests {
  @Test func aMessageSentBeforeTheAnswerBeganStandsAboveIt() {
    let fold = fold([
      turn("a", "mine is PC PNP", [text(0, "Got it.")]), joining("b", "and express entry", "a", at: 0),
    ])
    #expect(fold.turns.map(\.id) == ["a"])
    #expect(fold.row["b"] == "a")
    #expect(words(fold.turns) == ["mine is PC PNP", "and express entry", "Got it."])
  }

  @Test func aMessageSentMidwayPartsTheAnswerWhereItJoined() {
    // What the agent was saying is said to its end first.
    let fold = fold([
      turn("a", "Go", [text(0, "One "), text(1, "two"), text(2, "Three", "n")], status: "running"),
      joining("c", "Then", "a", at: 9), joining("b", "Wait", "a", at: 1),
    ])
    #expect(words(fold.turns) == ["Go", "One two", "Wait", "Three", "Then"])
    #expect(
      fold.turns[0].entries.map(\.id) == ["a:0", "joined:b", "a:2", "joined:c"])
  }

  @Test func stepsPartAroundAMessageOnlyWhenItSaysSomething() {
    func entries(_ said: String) -> [String] {
      var host = turn(
        "a", "Go",
        (0...1).map { NessaPart(offset: $0, kind: "tool", text: "", messageId: nil, toolId: "\($0)") })
      host.tools = (0...1).map {
        NessaTool(
          executionId: "a", toolId: "\($0)", title: "", kind: "execute", status: "completed",
          details: "", input: "")
      }
      return fold([host, joining("b", said, "a", at: 1)]).turns[0].entries.map(\.id)
    }
    #expect(entries("Wait") == ["steps:a:0", "joined:b", "steps:a:1"])
    #expect(entries("") == ["steps:a:0"])
  }

  @Test func aMessageJoinsTheTryItWasSentIntoOfARetriedTurn() {
    var second = turn("a2", "notice", [text(0, "Again")])
    second.resumedFrom = "a1"
    second.resumeAttempt = 1
    let fold = fold([
      turn("a1", "Go", [text(0, "First")], status: "failed"), joining("b", "Wait", "a1", at: 5), second,
      joining("c", "Now", "a2", at: 0),
    ])
    #expect(fold.turns.map(\.id) == ["a1"])
    #expect(fold.row["c"] == "a1")
    #expect(words(fold.turns) == ["Go", "First", "Wait", "Now", "Again"])
  }

  @Test func aMessageWhoseTurnIsNotListedStaysWhereItIs() {
    let turns = [joining("b", "Wait", "gone", at: 3), turn("c", "Next", [text(0, "Yes")])]
    #expect(fold(turns).turns == turns)
  }

  @Test func theTurnAMessageJoinedArrivingAboveItIsAPageAbove() {
    let shown = fold([turn("a", "Go", [text(0, "One")]), joining("b", "Wait", "a", at: 1)]).turns
    #expect(
      ThreadStart.prepended(
        old: .init(executionId: "b"), new: .init(executionId: "a"), in: shown))
  }

  @Test func whereAMessageJoinedIsReadFromTheGatewayAndKept() throws {
    let sent = Data(
      #"{"turnId":"b","turn":1,"userText":"Wait","attachments":[],"files":[],"status":"injected","steeringTarget":"a","steeringOffset":4,"parts":[]}"#
        .utf8)
    let read = try JSONDecoder().decode(NessaTurn.self, from: sent)
    #expect(read.steeringTarget == "a" && read.steeringOffset == 4)
    let kept = try JSONDecoder().decode(NessaTurn.self, from: JSONEncoder().encode(read))
    #expect(kept == read)
  }

  private func view(_ turns: [NessaTurn], asked: Bool = false) -> NessaConversationView {
    NessaConversationView(
      conversationId: "chat", messages: turns, permissions: [], truncated: false,
      interactionViewError: nil, runtime: nil,
      reviews: asked ? [.init(review: "r", origin: "harness", toolName: "t")] : nil)
  }

  @Test func aMessageJoinsOnlyARunningTurnWithNothingWaitingAhead() {
    let running = turn("a", "Go", status: "running")
    let waiting = turn("b", "Then this", status: "queued")
    #expect(view([turn("z", "Done"), running]).takesJoining)
    #expect(!view([turn("z", "Done")]).takesJoining)
    #expect(!view([waiting]).takesJoining)
    #expect(!view([running, waiting]).takesJoining)
    #expect(!view([running], asked: true).takesJoining)
  }

  @Test func onlyTheTurnTheAgentIsOnIsBeingAnswered() {
    let running = turn("a", "Go", status: "running")
    let waiting = turn("b", "Then this", status: "queued")
    let last = turn("c", "And this", status: "queued")
    #expect(view([running, waiting, last]).answering == "a")
    #expect(view([waiting, last]).answering == "b")
    #expect(view([turn("z", "Done")]).answering == nil)
  }
}
