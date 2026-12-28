import Foundation
import Testing

@testable import NessaFeatures

private let key = String(repeating: "a", count: 32)

private func row(_ ask: String) throws -> NessaConversation {
  try JSONDecoder().decode(
    NessaConversation.self,
    from: Data(
      #"{"sessionId":"c","title":"A chat","preview":null,"updatedAtMs":1,"running":false,"ask":\#(ask)}"#
        .utf8))
}
private func ask(_ more: String = "") -> String {
  #"{"askId":"\#(key)","question":"Which?","recommended":1,"reason":"Fast","askedAtMs":1,"choices":[{"label":"Pick a folder","consequence":"There","picks":"folder"},{"label":"This","consequence":"Now","undo":"easy"},{"label":"That","consequence":"Later"}]\#(more)}"#
}

@Test func anAsksChoicesAreTheOnesAPhoneCanMake() throws {
  let chat = try row(ask())
  let permission = try #require(chat.ask?.permission)
  #expect(NessaDecision.asks(permission))
  let decision = NessaDecision.from(permission: permission, fallbackBackground: nil)
  #expect(decision.question == "Which?")
  #expect(decision.choices.map(\.label) == ["This", "That"])
  #expect(decision.choices.map(\.option.label) == ["This", "That"])
  #expect(decision.recommendedChoice?.label == "This")
  #expect(decision.choices.first?.undo == .easy)
  #expect(chat.waits.map(\.permissionId) == [key])
  #expect(chat.waits[0].matches(permission))
}

@Test func anAskBeingScreenedIsNotPutToThePerson() throws {
  let screened = try row(ask(#","screeningDeadlineMs":9"#))
  #expect(screened.ask?.permission == nil && screened.waits.isEmpty)
  #expect(try row(ask(#","screeningDeadlineMs":9,"shownAtMs":8"#)).waits.count == 1)
}

@Test func anAskThatCannotBeReadLeavesTheChatListed() throws {
  let chat = try row(#"{"askId":4}"#)
  #expect(chat.id == "c" && chat.ask == nil)
}

@Test func aSavedListKeepsNothingThatWaited() throws {
  let saved = try JSONDecoder().decode(
    NessaConversation.self, from: JSONEncoder().encode(row(ask())))
  #expect(saved.title == "A chat" && saved.ask == nil && saved.waits.isEmpty)
}

@Test func onlyTheFirstChoiceOfAnAccessAskGivesFreedom() throws {
  let chat = try row(
    ask(#","access":{"mode":"full","grants":["One","Two","Three"]}"#))
  let asked = try #require(chat.ask)
  let permission = try #require(asked.permission)
  #expect(asked.freedom(for: .init(id: "0", label: "", effect: "allow")) == .full)
  #expect(asked.freedom(for: permission.options[0]) == nil)
  #expect(
    NessaDecision.from(permission: permission, fallbackBackground: nil).grants
      == ["One", "Two", "Three"])
  let alert = WorkAlert.review(
    chat.waits[0], asks: permission, in: "A chat", at: GatewayID(rawValue: "mac")!)
  #expect(alert.title == "Which?" && alert.body == "Fast" && alert.answers.isEmpty)
}

@Test func aPageIsListedOnceAsItWasSeenLast() {
  func page(_ address: String, at time: Double, open: Bool = false) -> BrowserPageEntry {
    .init(id: "\(address)\(time)", title: "T\n2", address: address, open: open, visitedAtMs: time)
  }
  let computer = [page("a", at: 1), page("b", at: 5), page("c", at: 1, open: true)]
  let phone = [page("a", at: 3), page("b", at: 4), page("c", at: 9), page("d", at: 2)]
  let joined = BrowserPageEntry.joined(computer, phone)
  #expect(joined.map(\.address) == ["b", "c", "a", "d"])
  #expect(joined.map(\.visitedAtMs) == [5, 1, 3, 2])
  let read = BrowserPageEntry.saved(phone.map(\.savedLine) + ["broken"])
  #expect(read.map(\.address) == ["a", "b", "c", "d"] && read[0].title == "T\n2")
}

@MainActor @Test func aPageOpenedOnOneComputerIsNotListedOnAnother() async {
  let preferences = InMemoryChatPreferences()
  func computer(_ address: String) async -> MessagesViewModel {
    let model = MessagesViewModel(
      service: MessagingService(repository: MockRepository()),
      credentials: InMemoryCredentialStore(), preferences: preferences)
    await model.connect(address: address, credential: "", instance: "phone")
    return model
  }
  let one = await computer("mock://one")
  let two = await computer("mock://two")
  one.visited("http://localhost:5173", title: "Shop", in: "default")
  #expect(one.visitedPages(in: "default").map(\.title) == ["Shop"])
  #expect(two.visitedPages(in: "default").isEmpty)
  #expect(await computer("mock://one").visitedPages(in: "default").count == 1)
}

@MainActor private func sample() async throws -> (MessagesViewModel, [String]) {
  let model = MessagesViewModel(
    service: MessagingService(
      repository: MockRepository(agents: SampleWorkStarting.agents, richDecisions: true)),
    credentials: InMemoryCredentialStore(), preferences: InMemoryChatPreferences())
  await model.connect(address: "mock://one", credential: "", instance: "phone")
  try await model.refreshList()
  return (model, SampleWorkChats.all(channel: "any").map(\.summary.id))
}

@Test @MainActor func answeringAnAskSaysTheChoiceInTheChat() async throws {
  let (model, chats) = try await sample()
  let asked = try #require(model.waitingPermission(in: chats[3]))
  #expect(model.agentsGlance.ids(.needsYou).contains(chats[3]))
  #expect(await model.answer(asked, option: asked.options[1], in: chats[3]) == .taken)
  #expect(model.waitingPermission(in: chats[3]) == nil && !model.waits(in: chats[3]))
  #expect(model.views[chats[3]]?.messages.last?.userText == "With the account")
  // Answered already, so it says no more.
  #expect(await model.answer(asked, option: asked.options[0], in: chats[3]) == .taken)
  #expect(model.views[chats[3]]?.messages.last?.userText == "With the account")
}

@Test @MainActor func approvingAnAccessAskGivesTheFreedomFirst() async throws {
  let (model, chats) = try await sample()
  let asked = try #require(model.waitingPermission(in: chats[4]))
  #expect(await model.answer(asked, option: asked.options[0], in: chats[4]) == .taken)
  #expect(model.views[chats[4]]?.run?.freedom == .auto)
  #expect(model.views[chats[4]]?.messages.last?.userText == "Approve")
}

@Test @MainActor func anAccessAskAnsweredElsewhereGivesNothing() async throws {
  let (model, chats) = try await sample()
  let asked = try #require(model.waitingPermission(in: chats[4]))
  let ask = try #require(asked.owner)
  try await model.service.answer(ask, label: "Not now", conversationID: chats[4])
  #expect(await model.answer(asked, option: asked.options[0], in: chats[4]) == .taken)
  await model.refresh(chats[4])
  #expect(model.views[chats[4]]?.run?.freedom == .ask)
}
