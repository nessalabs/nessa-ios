import Foundation
import Testing

@testable import NessaFeatures

private let chat = "fcd9bdb0-1111-4222-8333-444455556666"
private let turn = "0b5d5f4e-2222-4333-8444-555566667777"

/// The same samples the desktop and the gateway are held to.
@Test(arguments: [
  ("nessa://session/\(chat)", ChatAddress(chat: chat)),
  ("nessa://session/\(chat)/turn/\(turn)", ChatAddress(chat: chat, turn: .init(id: turn))),
  (
    "nessa://session/\(chat)/turn/\(turn)/reply",
    ChatAddress(chat: chat, turn: .init(id: turn, reply: true))
  ),
  (
    "nessa://session/\(chat)/turn/wake%3A1%2Fa%20%28%C3%A9%29%2A/reply",
    ChatAddress(chat: chat, turn: .init(id: "wake:1/a (é)*", reply: true))
  ),
])
func anAddressIsReadAndWrittenAsOnTheDesktop(text: String, address: ChatAddress) {
  #expect(ChatAddress(text) == address)
  #expect(address.text == text)
}

@Test(arguments: [
  "https://nessa.app", "nessa://settings", "nessa://session/", "nessa://session/a b",
  "nessa://session/\(chat)/turn", "nessa://session/\(chat)/turn/", "nessa://session/\(chat)/files/1",
  "nessa://session/\(chat)/turn/1/answer", "nessa://session/\(chat)/turn/%zz",
  "nessa://session/\(chat)/turn/1/reply/2",
])
func anAddressOfNoPlaceIsNone(text: String) {
  #expect(ChatAddress(text) == nil)
}

@Test func everyAddressOfNessasOwnIsKnownAsSuch() {
  #expect(ChatAddress.isOwn("nessa://settings"))
  #expect(ChatAddress.isOwn(" NESSA:anything"))
  #expect(!ChatAddress.isOwn("https://nessa.app"))
}

@Test func wordsNameChatsByIdOrAddress() {
  let text = "See \(chat), then nessa://session/\(chat)/turn/\(turn). Not 0b5d5f4e."
  let named = ChatAddress.named(in: text)
  #expect(named.map { String(text[$0.range]) } == [chat, "nessa://session/\(chat)/turn/\(turn)"])
  #expect(
    named.map { $0.address } == [
      ChatAddress(chat: chat), ChatAddress(chat: chat, turn: .init(id: turn)),
    ])
}

@Test func anIdInsideALongerNameNamesNoChat() {
  for text in ["x\(chat)", "\(chat)y", "run-\(chat)", "\(chat)_2", "nessa://session/\(chat)y"] {
    #expect(!ChatAddress.named(in: text).contains { $0.address.chat == chat }, "\(text)")
  }
  for text in ["(\(chat))", "\"\(chat)\".", "chat:\(chat),\(chat)"] {
    #expect(ChatAddress.named(in: text).first?.address.chat == chat, "\(text)")
  }
}

@Test func anIdIsFoundAfterOtherLetters() {
  let text = "Ünïcode … \(chat) é"
  #expect(ChatAddress.named(in: text).map { String(text[$0.range]) } == [chat])
}

private func pieces(_ markdown: String) -> [ChatWords.Piece] {
  MarkdownBlocks.parse(markdown).flatMap { block in
    ChatWords.pieces(of: block.text) {
      $0 == chat ? NamedChat(id: chat, title: "Fix Safari export", agent: "claude") : nil
    }
  }
}

private func words(_ pieces: [ChatWords.Piece]) -> [String] {
  pieces.map {
    switch $0 {
    case .words(let words): String(words.characters)
    case .chat(let chat, let words): "<\(chat.id == words.link.flatMap { ChatAddress($0.absoluteString) }?.chat ? "" : "!")\(String(words.characters))>"
    }
  }
}

@Test func wordsLinkedToAChatStayAndLeadThere() {
  #expect(
    words(pieces("Read [the **Safari** fix](nessa://session/\(chat)/turn/\(turn)) first."))
      == ["Read ", "<the Safari fix>", " first."])
}

@Test func aNamedChatShowsItsTitleAndIsNoCode() {
  let read = pieces("It is `\(chat)`, or \(chat).")
  #expect(words(read) == ["It is ", "<Fix Safari export>", ", or ", "<Fix Safari export>", "."])
  for case .chat(_, let words) in read {
    #expect(words.inlinePresentationIntent?.contains(.code) != true)
  }
}

@Test func aChatNobodyHasLeavesPlainWords() {
  let read = pieces("[An old chat](nessa://session/\(turn)), [a place](nessa://settings), `\(turn)`.")
  #expect(words(read) == ["An old chat, a place, \(turn)."])
  guard case .words(let words) = read.first else {
    Issue.record("No words")
    return
  }
  #expect(words.runs.allSatisfy { $0.link == nil })
}

@Test func otherLinksAreLeftAlone() {
  let text = AttributedString("nothing here")
  #expect(!ChatWords.nameChats(text))
  let link = MarkdownBlocks.parse("[Nessa](https://nessa.app)")[0].text
  #expect(!ChatWords.nameChats(link))
}

@Test func aLongTitleIsCutInALine() {
  let long = String(repeating: "a", count: 90)
  let read = ChatWords.pieces(of: AttributedString(chat)) {
    NamedChat(id: $0, title: long, agent: nil)
  }
  #expect(words(read)[0].count == ChatWords.longestTitle + 2)
}

private func reported(_ line: String, from source: NessaAgentSource?) -> NessaTurn {
  var turn = NessaTurn(
    executionId: "t", userText: line + "\n\nHello.", status: "completed", error: nil, parts: [])
  turn.agent = source
  return turn
}

@Test(arguments: [
  ("completed", "responded"), ("failed", "failed"), ("interrupted", "was interrupted"),
  ("cancelled", "was stopped"), ("refused", "declined"), ("output_limit", "hit its limit"),
  ("request_limit", "hit its limit"),
])
func aReportSaysHowTheOtherChatDid(outcome: String, verb: String) {
  let line =
    "[Thread report] Thread \(chat) finished the turn you sent it (execution \(turn)): \(outcome)."
  let source = NessaAgentSource(sessionId: chat, turnId: turn)
  #expect(reported(line, from: source).report?.outcome.verb == verb)
  #expect(reported(line, from: source).report?.chat == chat)
  #expect(reported(line, from: source).leastLines == 0)
  // Written by a person, or about another chat, it is nobody's report.
  #expect(reported(line, from: nil).report == nil)
  #expect(reported(line, from: .init(sessionId: turn, turnId: turn)).report == nil)
}

@Test func aReportOfNoKnownOutcomeIsNone() {
  let line = "[Thread report] Thread \(chat) finished the turn you sent it (execution \(turn)): exploded."
  #expect(reported(line, from: .init(sessionId: chat, turnId: turn)).report == nil)
}

@Test func theWriterOfAMessageIsRead() throws {
  let read = try JSONDecoder().decode(
    NessaTurn.self,
    from: Data(
      #"{"turnId":"t","userText":"Hi","status":"completed","parts":[],"agent":{"sessionId":"a","turnId":"b"}}"#
        .utf8))
  #expect(read.agent == NessaAgentSource(sessionId: "a", turnId: "b"))
}

@Test func aTurnHoldsItsTriesAndWhatJoinedIt() {
  var turn = reported("Hi", from: nil)
  turn.tries = ["t", "again"]
  var joined = turn
  joined.tries = ["joined"]
  turn.joined = [joined]
  #expect(["t", "again", "joined"].allSatisfy(turn.holds))
  #expect(!turn.holds("other"))
}
