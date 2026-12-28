import Foundation
import Testing

@testable import NessaFeatures

private let freedoms = [
  FreedomChoice(id: .ask, detail: "Asks"), FreedomChoice(id: .full, detail: "Never asks"),
]
private let agents = [
  AgentProfile(
    id: "claude", displayName: "Claude", defaultModel: "opus",
    models: [
      AgentModel(id: "opus", displayName: "Opus", supportsImages: true, freedoms: freedoms),
      AgentModel(id: "sonnet", displayName: "Claude Sonnet", supportsImages: true),
    ]),
  AgentProfile(id: "codex", displayName: "Codex"),
]
private let nessa = NessaChannel(channelId: "p1", name: "nessa", folder: "/nessa")
private let site = NessaChannel(channelId: "p2", name: "site", folder: "/site", agent: "codex")

private func form(_ project: NessaChannel? = nessa, habit: WorkStartHabit = .init())
  -> WorkStartForm
{
  var form = WorkStartForm(project: project, habit: habit)
  form.agents = agents
  return form
}

@Test func aNewChatStartsAsTheComputerWould() {
  #expect(
    form().start == WorkStart(project: "p1", agent: "claude", model: "opus", freedom: .ask))
  // A project with an agent of its own starts on it.
  #expect(form(site).start == WorkStart(project: "p2", agent: "codex"))
  #expect(WorkStartForm(project: nil).start == WorkStart())
}

@Test func aChoiceHoldsOnlyWhileTheComputerOffersIt() {
  let habit = WorkStartHabit(agent: "claude", model: "opus", freedom: .full, ownCopy: false)
  #expect(form(site, habit: habit).start.agent == "claude")
  #expect(form(habit: habit).freedom == .full)
  var moved = form(habit: habit)
  moved.pick(agent: "claude", model: "sonnet")
  // This model names no freedoms, so none is asked for.
  #expect(moved.start == WorkStart(project: "p1", agent: "claude", model: "sonnet"))
  #expect(form(habit: WorkStartHabit(agent: "gone", model: "gone")).start.model == "opus")
}

@Test func anOwnCopyStartsFromTheChosenBranchElseTheCurrentOne() {
  var form = form(habit: WorkStartHabit(ownCopy: true))
  #expect(form.base == nil)
  form.branches = WorkBranches(names: ["next", "main"], current: "main")
  #expect(form.base == WorkBase(branch: "main", ownCopy: true))
  form.pick(ownCopyOf: "next")
  #expect(form.base == WorkBase(branch: "next", ownCopy: true))
  form.branches = WorkBranches(names: ["old"])
  #expect(form.base == WorkBase(branch: "old", ownCopy: true))
  form.pick(ownCopyOf: nil)
  #expect(form.base == nil)
  #expect(!form.habit.ownCopy)
}

@Test func aBranchThatWasLeftOutIsFoundByItsWholeName() {
  let whole = WorkBranches(names: ["main", "next"], current: "main")
  #expect(whole.found(by: "NEX") == ["next"])
  #expect(whole.found(by: "older").isEmpty)
  let copies = WorkBranches(names: ["main", "nessa/chat-ab12", "nessa/icons"], current: "main")
  #expect(copies.withoutChatCopies().names == ["main", "nessa/icons"])
  let cut = WorkBranches(names: ["main", "next"], current: "main", cut: true)
  #expect(cut.found(by: " older ") == ["older"])
  #expect(cut.found(by: "next") == ["next"])
  #expect(cut.found(by: " ") == ["main", "next"])
  var form = form(habit: WorkStartHabit(ownCopy: true))
  form.branches = cut
  form.pick(ownCopyOf: "older")
  #expect(form.base == WorkBase(branch: "older", ownCopy: true))
  form.branches = whole
  #expect(form.base == WorkBase(branch: "main", ownCopy: true))
}

@Test func aHabitIsReadBackAsItWasKept() {
  let habit = WorkStartHabit(agent: "a", model: "m", freedom: .auto, ownCopy: true)
  #expect(WorkStartHabit(saved: habit.saved) == habit)
  #expect(WorkStartHabit(saved: [:]) == WorkStartHabit())
  #expect(WorkStartHabit(saved: ["freedom": "unknown"]).freedom == nil)
}

@Test func anAgentIsNamedOnceWithItsModel() {
  #expect(agents[0].label(with: agents[0].models[0]) == "Claude, Opus")
  #expect(agents[0].label(with: agents[0].models[1]) == "Claude Sonnet")
  #expect(agents[1].label(with: nil) == "Codex")
}

@Test func aCreationSavedBeforeItHadABranchStillReads() throws {
  let id = UUID().uuidString.lowercased()
  let saved = Data(
    #"{"create":{"_0":{"requestID":"\#(id)","conversationID":"\#(id)","agent":"claude"}}}"#.utf8)
  let command = try JSONDecoder().decode(PreparedConversationCommand.self, from: saved)
  guard case .create(let creation) = command else { Issue.record("not a creation"); return }
  #expect(creation.freedom == nil)
  #expect(creation.base == nil)
  let based = PreparedConversationCommand.create(
    .init(
      requestID: id, conversationID: id, agent: "claude", model: nil, freedom: .full,
      base: WorkBase(branch: "main", ownCopy: true)))
  #expect(
    try JSONDecoder().decode(
      PreparedConversationCommand.self, from: JSONEncoder().encode(based)) == based)
}

@Test func aModelSavedBeforeItHadFreedomsStillReads() throws {
  let saved = Data(#"{"id":"m","displayName":"M","supportsImages":true}"#.utf8)
  #expect(try JSONDecoder().decode(AgentModel.self, from: saved).freedoms.isEmpty)
}

@Test func theComputersDefaultAgentComesFirst() throws {
  let answer = Data(
    #"""
    {"defaultAgent":"codex","items":[
      {"agent":"claude","displayName":"Claude","defaultModel":"o","models":[
        {"modelId":"o","displayName":"Opus","imageInput":true,"approvalModes":[
          {"id":"ask","name":"Ask","description":"Asks"},
          {"id":"later","name":"Later","description":"Unknown here"}]}]},
      {"agent":"codex","displayName":"Codex","defaultModel":"g","models":[]}]}
    """#.utf8)
  let profiles = try JSONDecoder().decode(GatewayAgentListDTO.self, from: answer).profiles
  #expect(profiles.map(\.id) == ["codex", "claude"])
  #expect(profiles[1].models[0].freedoms == [FreedomChoice(id: .ask, detail: "Asks")])
}

private actor Branches: WorkStarting {
  private var answers: [Result<WorkBranches, any Error>]
  init(_ answers: Result<WorkBranches, any Error>...) { self.answers = answers }
  func branches(of project: String) throws -> WorkBranches { try answers.removeFirst().get() }
  func setModel(_ model: String, agent: String?, in chat: String) {}
  func setFreedom(_ freedom: AgentFreedom, in chat: String) {}
}

@MainActor private func connected(_ name: String = "start") async -> MessagesViewModel {
  let repository = MockRepository(agents: agents)
  let store = MessagesViewModel(
    service: MessagingService(repository: repository, directory: repository),
    credentials: InMemoryCredentialStore(), preferences: InMemoryChatPreferences())
  await store.connect(address: "mock://\(name)", credential: "", instance: "test")
  return store
}

@Test @MainActor func aNewChatWaitsForTheBranchItsCopyStartsFrom() async throws {
  let store = await connected()
  let project = try #require(store.channels.first)
  store.startHabits.keep(WorkStartHabit(ownCopy: true), in: project.id)
  let model = NewChatModel(
    store: store,
    starting: Branches(
      .failure(NessaGatewayError.timeout), .success(WorkBranches(names: ["main"]))),
    project: project.id)
  #expect(!model.settled)
  await model.readBranches()
  #expect(model.branches == .failed)
  #expect(!model.settled)
  await model.readBranches()
  #expect(model.branches == .ready)
  #expect(model.settled)
  #expect(model.take().base == WorkBase(branch: "main", ownCopy: true))
}

@Test(arguments: ["not_a_repository", WorkRefusal.notOffered.code]) @MainActor
func aProjectWithoutBranchesOffersNone(_ code: String) async throws {
  let store = await connected()
  let model = NewChatModel(
    store: store, starting: Branches(.failure(WorkRefusal(code: code))),
    project: store.channels.first?.id)
  await model.readBranches()
  #expect(model.branches == .none)
  #expect(model.settled)
}

@Test @MainActor func theNextChatInAProjectStartsTheSameWay() async throws {
  let store = await connected()
  let project = try #require(store.channels.first)
  let model = NewChatModel(store: store, starting: nil, project: project.id)
  model.pick(agent: "claude", model: "opus")
  model.pick(.full)
  #expect(model.take().freedom == .full)
  let next = NewChatModel(store: store, starting: nil, project: project.id)
  #expect(next.choices.freedom == .full)
  next.move(to: nil)
  #expect(next.choices.project == nil)
  #expect(next.choices.freedom == .ask)
}

@Test @MainActor func aStartedChatRunsOnTheChosenAgent() async throws {
  let store = await connected()
  let outgoing = OutgoingMessagesViewModel()
  let id = outgoing.start(
    HomeFirstMessage(text: "Hello", attachments: []),
    as: WorkStart(agent: "claude", model: "sonnet"), store: store)
  for _ in 0..<400 where !outgoing.messages.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
  #expect(outgoing.messages.isEmpty)
  #expect(store.views[id]?.runtime?.model == "sonnet")
}

@Test @MainActor func aDraftChangedElsewhereIsTakenUpOnReturn() {
  let shelf = DraftShelf(preferences: InMemoryChatPreferences())
  let (bar, screen) = (ComposerDraftViewModel(), ComposerDraftViewModel())
  bar.live(on: shelf, as: "new:p1")
  bar.text = "Fix it"
  screen.live(on: shelf, as: "new:p1")
  #expect(screen.text == "Fix it")
  screen.text = ""
  bar.live(on: shelf, as: "new:p1")
  #expect(bar.text.isEmpty)
}

@Test func mentionsNameOpenWorkFirstAndAnythingSearchedFor() {
  let old = GitHubIssue(
    item: GitHubItem(repository: GitHubRepository("a/b")!, number: 7), title: "Old bug", open: false, author: "x",
    updatedAtMs: 1)
  let open = GitHubIssue(
    item: GitHubItem(repository: GitHubRepository("a/b")!, number: 8), title: "New bug", labels: ["bug"],
    author: "x", updatedAtMs: 2)
  let feed = GitHubFeed(issues: [old, open], pulls: [])
  #expect(WorkMention.items(in: feed, matching: "").map(\.text) == ["#8"])
  #expect(WorkMention.items(in: feed, matching: "bug").map(\.text) == ["#8", "#7"])
  #expect(WorkMention.items(in: feed, matching: "#7").map(\.text) == ["#7"])
  let other = GitHubPull(
    item: GitHubItem(repository: GitHubRepository("a/c")!, number: 8), title: "Other", author: "x", branch: "y",
    updatedAtMs: 3)
  let both = GitHubFeed(issues: [open], pulls: [other])
  #expect(WorkMention.items(in: both, matching: "").map(\.text) == ["a/c#8", "a/b#8"])
}

@Test func aFileIsMentionedOnceAndSpacedFromTheWords() {
  let files = WorkMention.files(in: [
    FileMatch(path: "src/a.ts"), FileMatch(path: "src/a.ts", line: 3, text: "x"),
    FileMatch(path: "b.md"),
  ])
  #expect(files.map(\.text) == ["src/a.ts", "b.md"])
  #expect(files.map(\.detail) == ["src", ""])
  #expect(files[0].added(to: "Look at") == "Look at src/a.ts ")
  #expect(files[0].added(to: "") == "src/a.ts ")
  #expect(files[0].added(to: "Look at ") == "Look at src/a.ts ")
}

@Test func aChatSaysHowItRunsAndWhatItIsChangingTo() throws {
  let sent = Data(
    #"""
    {"sessionId":"a","messages":[],"permissions":[],"truncated":false,"agent":"claude",
    "model":"opus","approvalMode":"ask","approvalModes":[{"id":"ask","description":"Asks."},
    {"id":"later","description":"Unknown here."},{"id":"full","description":"Runs."}],
    "approvalModeChange":{"requestId":"r","requestedMode":"full","status":"changing"}}
    """#.utf8)
  let view = try JSONDecoder().decode(NessaConversationView.self, from: sent)
  let run = try #require(view.run)
  #expect(run.nextModel == "opus")
  #expect(run.freedom == .ask && run.nextFreedom == .full)
  #expect(run.freedoms.map(\.id) == [.ask, .full])
  let kept = try JSONDecoder().decode(
    NessaConversationView.self, from: try JSONEncoder().encode(view))
  #expect(kept == view)
}

@Test func aChatThatDoesNotSayHowItRunsStillReads() throws {
  let sent = Data(#"{"sessionId":"a","messages":[],"permissions":[],"truncated":false}"#.utf8)
  #expect(try JSONDecoder().decode(NessaConversationView.self, from: sent).run == nil)
}
