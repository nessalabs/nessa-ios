import Foundation
import Testing

@testable import NessaFeatures

private let chat = "00000000-0000-4000-8000-000000000002"

/// The development fixture whose answers can fail, before or after they land.
private actor FailingAnswers: MessagingRepository {
  enum Fault { case none, lost, replyLost }
  let base = MockRepository()
  private var fault = Fault.none
  func fail(_ fault: Fault) { self.fault = fault }
  func connect(address: String, credential: String, instance: String) async {
    await base.connect(address: address, credential: credential, instance: instance)
  }
  func list() async throws -> NessaConversationList { try await base.list() }
  func listArchived() async throws -> NessaConversationList { try await base.listArchived() }
  func setArchived(_ archived: Bool, conversationID: String) async throws {
    try await base.setArchived(archived, conversationID: conversationID)
  }
  func read(_ id: String) async throws -> NessaConversationView { try await base.read(id) }
  func create(agent: String?, model: String?) async throws -> String {
    try await base.create(agent: agent, model: model)
  }
  func send(_ text: String, attachments: [DraftAttachment], conversationID: String) async throws
    -> String
  { try await base.send(text, attachments: attachments, conversationID: conversationID) }
  func answer(_ permission: NessaPermission, option: NessaPermission.Option, conversationID: String)
    async throws
  {
    if fault == .lost { throw NessaGatewayError.timeout }
    try await base.answer(permission, option: option, conversationID: conversationID)
    if fault == .replyLost { throw NessaGatewayError.timeout }
  }
  func delete(_ conversationID: String) async throws { try await base.delete(conversationID) }
  func imageData(for attachment: NessaStoredAttachment) async throws -> Data? {
    try await base.imageData(for: attachment)
  }
  func disconnect() async { await base.disconnect() }
}

@MainActor private func ready(_ repository: FailingAnswers) async throws -> (
  MessagesViewModel, NessaPermission, NessaPermission.Option
) {
  let model = MessagesViewModel(
    service: MessagingService(repository: repository), credentials: InMemoryCredentialStore(),
    preferences: InMemoryChatPreferences())
  await model.connect(address: "mock://one", credential: "", instance: "phone")
  await model.refresh(chat)
  let permission = try #require(model.waitingPermission(in: chat))
  return (model, permission, try #require(permission.options.first))
}

@Test @MainActor func anAnswerThatDoesNotGetThroughSaysSoAndStillWaits() async throws {
  let repository = FailingAnswers()
  let (model, permission, option) = try await ready(repository)
  await repository.fail(.lost)
  let answer = await model.answer(permission, option: option, in: chat)
  guard case .failed(let words) = answer else {
    Issue.record("the lost answer was reported as taken")
    return
  }
  #expect(!words.isEmpty)
  #expect(model.waitingPermission(in: chat) == permission)
  await repository.fail(.none)
  #expect(await model.answer(permission, option: option, in: chat) == .taken)
  #expect(model.waitingPermission(in: chat) == nil)
}

@Test @MainActor func anAnswerWhoseReplyWasLostIsTaken() async throws {
  let repository = FailingAnswers()
  let (model, permission, option) = try await ready(repository)
  await repository.fail(.replyLost)
  #expect(await model.answer(permission, option: option, in: chat) == .taken)
  #expect(model.waitingPermission(in: chat) == nil)
}

@Test @MainActor func anAnswerWithoutAConnectionSaysSo() async throws {
  let (model, permission, option) = try await ready(FailingAnswers())
  await model.manualDisconnect()
  #expect(
    await model.answer(permission, option: option, in: chat)
      == .failed(DecisionAnswer.notConnected))
}

@Test @MainActor func projectsOfOneNameOnOneComputerAreSeparateFilters() throws {
  let gateway = try #require(GatewayID(rawValue: "mac"))
  func waiting(_ chat: String, project: String) -> GatewaysViewModel.MergedDecision {
    .init(
      id: GatewayItemID(gateway: gateway, raw: chat), permission: nil,
      source: DecisionSource(
        chatName: chat, agentName: "Claude", projectName: "app", projectID: project,
        updatedAtMs: nil, preview: nil),
      computerLabel: nil)
  }
  let filters = DecisionsView.uniqueProjects([
    waiting("a", project: "ch_1"), waiting("b", project: "ch_2"), waiting("c", project: "ch_1"),
  ])
  #expect(filters.map(\.id.raw) == ["ch_1", "ch_2"])
  #expect(filters.map(\.title) == ["app", "app (2)"])
}

@Test @MainActor func projectActivityMatchesReadingEachProjectOnItsOwn() async throws {
  let (model, _, _) = try await ready(FailingAnswers())
  let activity = model.projectActivity()
  let projects = Set(model.conversations.compactMap(\.channelId))
  #expect(!projects.isEmpty)
  for project in projects {
    let chats = model.conversations(inChannel: project)
    let read = activity[project]
    #expect(read?.latestMs == chats.map(\.updatedAtMs).max())
    #expect((read?.waiting ?? false) == chats.contains { model.waitingPermission(in: $0.id) != nil })
    #expect((read?.unread ?? false) == chats.contains { model.unreadChats.contains($0.id) })
  }
}
