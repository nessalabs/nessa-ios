import Foundation
import Testing

@testable import NessaFeatures

private actor Reads {
  private(set) var names: [String] = []
  var failing = false
  func fail(_ failing: Bool) { self.failing = failing }
  func read(_ name: String) throws -> String {
    names.append(name)
    if failing { throw NessaGatewayError.disconnected }
    return "what \(name) asks"
  }
}

@Test func whatWaitsIsReadOnceAndForgottenOnceItNoLongerDoes() async {
  let reads = Reads()
  let details = WaitingDetails<String>()
  func resolve(_ names: [String], in chat: String = "chat") async -> [String] {
    await details.resolve(names, in: chat) { try await reads.read($0) }
  }
  #expect(await resolve(["a", "b"]) == ["what a asks", "what b asks"])
  #expect(await resolve(["b", "a"]) == ["what b asks", "what a asks"])
  #expect(await reads.names == ["a", "b"])
  // Another chat's names are its own.
  _ = await resolve([], in: "other")
  _ = await resolve(["b"])
  _ = await resolve(["a", "b"])
  #expect(await reads.names == ["a", "b", "a"])
}

@Test func whatCouldNotBeReadIsLeftOutAndTriedAgainLater() async {
  let reads = Reads()
  await reads.fail(true)
  let patient = WaitingDetails<String>(retryAfter: 60)
  let eager = WaitingDetails<String>(retryAfter: 0)
  for details in [patient, eager] {
    #expect(await details.resolve(["a"], in: "chat") { try await reads.read($0) }.isEmpty)
  }
  await reads.fail(false)
  #expect(await patient.resolve(["a"], in: "chat") { try await reads.read($0) }.isEmpty)
  #expect(await eager.resolve(["a"], in: "chat") { try await reads.read($0) } == ["what a asks"])
}

@Test func anAnsweredQuestionNoLongerWaitsAndTheChatKeepsItsSteps() async throws {
  let repository = MockRepository(richDecisions: true)
  try await repository.connect(address: "", credential: "", instance: "")
  let service = MessagingService(repository: repository)
  let chats = SampleWorkChats.all(channel: "any").map(\.summary.id)
  let view = try await service.read(chats[2])
  let question = try #require(view.asked.first)
  let steps = view.messages.flatMap(\.runs)
  try await service.answer(
    question, choices: [.init(key: "fifth", values: ["replace"])], conversationID: chats[2])
  let answered = try await service.read(chats[2])
  #expect(answered.asked.isEmpty && answered.questions.isEmpty)
  #expect(!steps.isEmpty && answered.messages.flatMap(\.runs) == steps)
  await #expect(throws: (any Error).self) {
    try await service.answer(question, choices: nil, conversationID: chats[2])
  }
}

@Test func theSamplePushAsksOnceAndNamesItsCommits() async throws {
  let repository = MockRepository(richDecisions: true)
  try await repository.connect(address: "", credential: "", instance: "")
  let id = SampleWorkChats.all(channel: "any")[1].summary.id
  let permission = try #require(try await repository.read(id).permissions.first)
  let request = ApprovalRequest(permission)
  #expect(request.title == "Push 3 commits to GitHub?")
  #expect(request.detail == "To the branch split-panes. Main is not touched.")
  try await repository.answer(
    permission, option: try #require(request.allow), conversationID: id)
  let view = try await repository.read(id)
  #expect(view.permissions.isEmpty && view.messages.contains { !$0.runs.isEmpty })
}
