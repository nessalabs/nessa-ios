import Foundation
import Testing

@testable import NessaFeatures

private func handoff(
  _ id: String, offered: Bool = false, _ side: Handoff.Side, _ stage: Handoff.Stage,
  title: String? = nil, chat: String? = nil, stuck: Bool = false
) -> Handoff {
  Handoff(
    id: id, offered: offered, side: side, stage: stage, person: "mira", title: title, chat: chat,
    stuck: stuck)
}

@Test func aProjectListsOffersEverywhereAndSentChatsWhereTheyLive() {
  let list = HandoffList(items: [
    handoff("offer", offered: true, .received, .asked),
    handoff("coming", .received, .arriving, chat: "c1"),
    handoff("open", .received, .here, chat: "c2"),
    handoff("back", .received, .over, chat: "c3"),
    handoff("mine", .given, .theirs, chat: "here"),
    handoff("other", .given, .theirs, chat: "elsewhere"),
  ])
  let shown = list.shown { $0 == "here" }
  #expect(shown.received.map(\.id) == ["offer", "coming"])
  #expect(shown.sent.map(\.id) == ["mine"])
}

@Test func onlyWhatCanBeEndedOffersAWay() {
  #expect(handoff("a", offered: true, .received, .asked).wish == nil)
  #expect(handoff("a", .given, .asked).wish == .cancel)
  #expect(handoff("a", .given, .theirs).wish == .takeBack)
  #expect(handoff("a", .given, .returning).wish == nil)
  #expect(handoff("a", .given, .returning, stuck: true).wish == .takeBack)
  #expect(handoff("a", .received, .here).wish == .handBack)
  #expect(handoff("a", .received, .over).wish == nil)
}

@Test func theComputerIsAskedMoreOftenWhileAChatIsOnItsWay() {
  #expect(HandoffsModel.pace([]) == .seconds(60))
  #expect(HandoffsModel.pace([handoff("a", .given, .theirs)]) == .seconds(10))
  #expect(
    HandoffsModel.pace([handoff("a", .given, .theirs), handoff("b", .received, .arriving)])
      == .seconds(2))
  // One that is stuck won't move by itself.
  #expect(HandoffsModel.pace([handoff("a", .given, .returning, stuck: true)]) == .seconds(60))
}

@Test func handoffWordsKeepNamesAsTheyAreWritten() {
  #expect(HandoffCopy.sentence("the chat is busy", about: "mira") == "The chat is busy.")
  #expect(HandoffCopy.sentence("mira is offline", about: "mira") == "mira is offline.")
  #expect(HandoffCopy.sentence("Try again!", about: "mira") == "Try again!")
  #expect(HandoffCopy.sentence("", about: "mira") == "")
  #expect(HandoffCopy.username(" @mira ") == "mira")
  #expect(HandoffCopy.username("@") == "")
  #expect(HandoffCopy.title(handoff("a", .given, .asked), chatName: nil) == "Chat with mira")
  #expect(HandoffCopy.title(handoff("a", .given, .asked), chatName: "Signing") == "Signing")
}

@Test func handoffAnswersAreReadAsTheGatewaySendsThem() throws {
  let held = try JSONDecoder().decode(
    HandoffsDTO.self,
    from: Data(
      """
      {"items":[{"sessionId":"s1","side":"given","stage":"returning","username":"mira",
      "trouble":"it is lost","told":null},{"sessionId":"s2","side":"given","stage":"teleporting",
      "username":"jon","trouble":null,"told":null}],"complete":true}
      """.utf8))
  // A stage this build doesn't know is left out, and the rest still shows.
  let handoffs = held.items.compactMap(\.handoff)
  #expect(handoffs.map(\.id) == ["s1"])
  #expect(handoffs.first?.wish == .takeBack)
  #expect(handoffs.first?.note == "it is lost")
  let outcome = try JSONDecoder().decode(
    HandoffOutcomeDTO.self, from: Data(#"{"handover":null,"stays":"mira is busy"}"#.utf8))
  #expect(outcome.stays == "mira is busy")
}

@Test @MainActor func followingHandoffsHearsWhatHappens() async throws {
  let port = SampleHandoffs()
  let model = HandoffsModel()
  let following = Task { await model.follow(port) }
  defer { following.cancel() }
  while model.list.value == nil { await Task.yield() }
  let offers = try #require(model.list.value).items.filter(\.offered)
  #expect(!offers.isEmpty)
  _ = await port.decline(offers[0].id)
  while model.list.value?.items.contains(where: { $0.id == offers[0].id }) == true {
    await Task.yield()
  }
  #expect(model.list.value?.items.count == 2)
}
