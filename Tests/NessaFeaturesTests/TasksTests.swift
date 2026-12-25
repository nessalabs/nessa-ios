import Foundation
import Testing

@testable import NessaFeatures

private func task(
  _ number: Int, _ status: NessaTaskStatus, priority: NessaTaskPriority = .none,
  project: String = NessaChannel.defaultID, title: String? = nil, updated: Double = 0,
  seq: UInt64 = 1, version: UInt64 = 1, lead: String? = nil
) -> NessaTask {
  NessaTask(
    id: String(format: "iss_%032x", number), number: number, projectID: project,
    title: title ?? "Task \(number)", status: status, priority: priority,
    leadThreadID: lead, createdBy: NessaTaskActor(kind: .person, id: "owner"), createdAtMs: 0,
    updatedAtMs: updated, version: version, changeSeq: seq)
}

// MARK: Domain

@Test func tabsHoldTheDesktopStatuses() {
  #expect(NessaTaskTab.active.statuses == [.working, .review, .todo])
  #expect(NessaTaskTab.backlog.statuses == [.backlog])
  #expect(NessaTaskTab.done.statuses == [.done, .canceled])
  #expect(Set(NessaTaskTab.all.statuses) == Set(NessaTaskStatus.allCases))
}

@Test func groupsFollowTheTabOrderNewestFirst() {
  let board = NessaTaskBoard([
    task(1, .todo, updated: 10), task(2, .working, updated: 5), task(3, .todo, updated: 30),
    task(4, .review), task(5, .backlog), task(6, .done),
  ])
  let groups = board.groups(tab: .active)
  #expect(groups.map(\.status) == [.working, .review, .todo])
  #expect(groups.last?.tasks.map(\.number) == [3, 1])
  #expect(board.groups(tab: .done).map(\.status) == [.done])
  let counts = board.counts()
  #expect(counts[.active] == 4)
  #expect(counts[.backlog] == 1)
  #expect(counts[.done] == 1)
  #expect(counts[.all] == 6)
}

@Test func groupsAndCountsKeepToOneProject() {
  let board = NessaTaskBoard([task(1, .todo), task(2, .todo, project: "ch_aaaaaaaaaa")])
  #expect(board.counts(in: "ch_aaaaaaaaaa")[.active] == 1)
  #expect(board.groups(tab: .active, projectID: "ch_aaaaaaaaaa").first?.tasks.map(\.number) == [2])
}

@Test func searchMatchesTitleLabelsAndNumber() {
  var labeled = task(211, .todo, title: "Phone sign-in with Nessa Cloud")
  labeled.labels = ["pairing"]
  #expect(NessaTaskBoard.matches(labeled, query: "phone cloud"))
  #expect(NessaTaskBoard.matches(labeled, query: "#211"))
  #expect(NessaTaskBoard.matches(labeled, query: "211"))
  #expect(NessaTaskBoard.matches(labeled, query: "pairing"))
  #expect(!NessaTaskBoard.matches(labeled, query: "relay"))
  let board = NessaTaskBoard([labeled, task(5, .todo)])
  #expect(board.groups(tab: .active, query: "#211").flatMap(\.tasks).map(\.number) == [211])
}

@Test func changesApplyOnlyAboveTheHeldSequence() {
  var board = NessaTaskBoard([task(1, .todo, seq: 5)])
  board.apply([task(1, .done, seq: 4)])
  #expect(board[task(1, .todo).id]?.status == .todo)
  board.apply([task(1, .working, seq: 6), task(2, .backlog, seq: 7)])
  #expect(board[task(1, .todo).id]?.status == .working)
  #expect(board[task(2, .todo).id]?.status == .backlog)
}

@Test func movesFollowTheGatewayRules() {
  #expect(NessaTaskMove.between(.todo, .done) == .setStatus(.close))
  #expect(NessaTaskMove.between(.working, .canceled) == .setStatus(.cancel))
  #expect(NessaTaskMove.between(.done, .todo) == .setStatus(.reopen))
  #expect(NessaTaskMove.between(.todo, .backlog) == .setStatus(.park))
  #expect(NessaTaskMove.between(.backlog, .todo) == .setStatus(.unpark))
  #expect(NessaTaskMove.between(.review, .todo) == .releaseLead)
  #expect(NessaTaskMove.between(.todo, .working) == nil)
  #expect(NessaTaskMove.between(.todo, .review) == nil)
  #expect(NessaTaskMove.between(.done, .done) == nil)
  #expect(NessaTaskMove.between(.working, .backlog) == nil)
  #expect(NessaTaskMove.between(.canceled, .done) == nil)
  // A done task is reopened, not canceled.
  #expect(NessaTaskMove.between(.done, .canceled) == nil)
}

@Test func eventsReadAsQuietLines() {
  let name: (String) -> String = { $0 == "t1" ? "Coordinator" : "Agent" }
  let moved = NessaTaskEvent(change: .statusChanged, from: "working", to: "review")
  #expect(moved.summary(name: name) == "moved to In review")
  #expect(moved.status == .review)
  #expect(NessaTaskEvent(change: .statusChanged, to: "working").summary(name: name) == "started working")
  #expect(NessaTaskEvent(change: .opened, to: "backlog").status == .backlog)
  #expect(NessaTaskEvent(change: .opened).summary(name: name) == "created this")
  #expect(NessaTaskEvent(change: .priorityChanged, to: "urgent").summary(name: name) == "set priority to Urgent")
  #expect(NessaTaskEvent(change: .handedTo, threadID: "t1").summary(name: name) == "handed the lead to Coordinator")
  #expect(NessaTaskEvent(change: .handedTo, threadID: "t1").status == nil)
}

@Test func titlesAndPriorities() {
  #expect(NessaTaskStatus.todo.title == "To do")
  #expect(NessaTaskStatus.review.title == "In review")
  #expect(!NessaTaskStatus.canceled.isOpen && NessaTaskStatus.backlog.isOpen)
  #expect(NessaTaskPriority.menuOrder.last == NessaTaskPriority.none)
  #expect(NessaTaskActor(kind: .thread, id: "c").isAgent)
  #expect(!NessaTaskActor(kind: .person, id: "p").isAgent)
}

// MARK: Wire mapping

private let cardJSON = #"""
  {"issueId":"iss_0000000000000000000000000000000d","number":13,"projectId":"ch_aaaaaaaaaa",
   "title":"Book flights","descriptionBytes":0,"status":"review","priority":"high",
   "labels":["trip"],"external":[],"createdBy":{"kind":"person","id":"p1"},"createdAtMs":1000,
   "updatedAtMs":2000,"revision":4,"changeSeq":9,"lead":{"sessionId":"conv-1","startedAtMs":1500},
   "helpers":[],"childCount":0,"doneChildren":0,"helperCount":0,"entryCount":3,"lastEntryAtMs":2000}
  """#

@Test func cardsMapToTasks() throws {
  let card = try #require(
    try JSONDecoder().decode(IssueCardDTO.self, from: Data(cardJSON.utf8)).task)
  #expect(card.id == "iss_0000000000000000000000000000000d")
  #expect(card.number == 13 && card.reference == "#13")
  #expect(card.projectID == "ch_aaaaaaaaaa")
  #expect(card.status == .review && card.priority == .high)
  #expect(card.labels == ["trip"])
  #expect(card.leadThreadID == "conv-1")
  #expect(card.createdBy == NessaTaskActor(kind: .person, id: "p1"))
  #expect(card.version == 4 && card.changeSeq == 9 && card.entryCount == 3)
  #expect(card.updatedAtMs == 2000)
}

@Test func aCardWithAnUnknownStatusIsLeftOutAndTheListSurvives() throws {
  let unknown = cardJSON.replacingOccurrences(of: #""review""#, with: #""someday""#)
  let broken = #"{"issueId":"iss_x","number":"seven"}"#
  let other = cardJSON.replacingOccurrences(of: #""number":13"#, with: #""number":14"#)
  let json = "[\(unknown),\(broken),\(other)]"
  let cards = try JSONDecoder().decode([Lossy<IssueCardDTO>].self, from: Data(json.utf8))
  #expect(cards.tasks.map(\.number) == [14])
  // The one task an answer is about has to be readable, and says the phone is out of date.
  let card = try JSONDecoder().decode(IssueCardDTO.self, from: Data(unknown.utf8))
  #expect(throws: NessaTaskRefusal(code: "issue_unknown_status")) { try card.known() }
  #expect(NessaTaskRefusal(code: "issue_unknown_status").reason == .phoneOutdated)
}

@Test func anUnknownPriorityReadsAsNoneAndAnUnknownActorAsSomeone() throws {
  let json = cardJSON.replacingOccurrences(of: #""high""#, with: #""critical""#)
    .replacingOccurrences(of: #"{"kind":"person","id":"p1"}"#, with: #"{"kind":"robot","id":"r"}"#)
  let card = try #require(try JSONDecoder().decode(IssueCardDTO.self, from: Data(json.utf8)).task)
  #expect(card.priority == .none && card.status == .review)
  #expect(card.createdBy == NessaTaskActor(kind: .other, id: "r"))
  #expect(TaskNames(project: { $0 }, thread: { $0 }).actor(card.createdBy) == "Someone")
}

private func followingTasks(_ follows: inout GatewayFollows) throws
  -> (AsyncThrowingStream<NessaTaskUpdate, Error>, String)
{
  let (stream, continuation) = AsyncThrowingStream<NessaTaskUpdate, Error>.makeStream()
  follows.begin(
    "tasks", method: "issues.follow", params: .init(), slot: nil,
    reader: TaskFollowReader(continuation: continuation))
  let asked = follows.ask("tasks")
  return (stream, try #require(asked).params.followId)
}
private func numbers(_ update: NessaTaskUpdate?) -> [Int] {
  switch update {
  case .whole(let tasks), .changed(let tasks): tasks.map(\.number)
  case nil: []
  }
}

@Test func tasksComeWholeThenAsTheyChangeWithoutACardThatCannotBeRead() async throws {
  var follows = GatewayFollows()
  let (stream, id) = try followingTasks(&follows)
  let unknown = cardJSON.replacingOccurrences(of: #""review""#, with: #""someday""#)
  func tell(_ fields: String) {
    let payload = Data(#"{"followId":"\#(id)",\#(fields)}"#.utf8)
    #expect(follows.receive("follows.changed", payload: payload) == .taken)
  }
  tell(#""whole":true,"more":true,"change":{"issue":\#(unknown)}"#)
  tell(#""change":{"issue":\#(cardJSON)}"#)
  tell(#""change":{"issue":\#(unknown)}"#)
  tell(#""change":{"counts":{"projects":[]}}"#)
  tell(#""change":{"issue":\#(cardJSON)}"#)
  tell(#""whole":true"#)
  let refused = #"{"followId":"\#(id)","again":false,"refusal":{"code":"issue_not_permitted"}}"#
  #expect(follows.receive("follows.ended", payload: Data(refused.utf8)) == .taken)
  var updates = stream.makeAsyncIterator()
  let first = try await updates.next()
  let second = try await updates.next()
  #expect(numbers(first) == [13] && numbers(second) == [13])
  if case .whole = first {} else { Issue.record("the first is everything held") }
  if case .changed = second {} else { Issue.record("the second is a change") }
  #expect(try await updates.next() == .whole([]))
  await #expect(throws: NessaTaskRefusal(code: "issue_not_permitted")) {
    _ = try await updates.next()
  }
}

@Test func refusalsNameWhyInTheirOwnWords() {
  #expect(NessaTaskRefusal(code: "not_allowed").reason == .notPermitted)
  #expect(NessaTaskRefusal(code: "not_supported").reason == .unsupported)
  #expect(NessaTaskRefusal(code: "unadvertised_method").reason == .unsupported)
  #expect(NessaTaskRefusal(code: "revision_moved").reason == .stale)
  #expect(NessaTaskRefusal(code: nil).reason == .unanswered)
  #expect(TaskCopy.message(NessaTaskRefusal(code: "not_supported")) == TaskCopy.unsupported)
  #expect(TaskCopy.message(NessaTaskRefusal(code: "whatever")) == "Your Mac refused the change.")
}

@Test func advertisedMethodsDecideEachAbility() {
  #expect(NessaGatewayClient.taskAbilities(advertised: []).isEmpty)
  #expect(NessaGatewayClient.taskAbilities(advertised: ["issues.subscribe", "issues.page"]).isEmpty)
  let reading = NessaGatewayClient.taskAbilities(
    advertised: ["issues.follow", "issues.get", "issues.addComment"])
  #expect(reading == [.follow, .read, .comment])
  #expect(!reading.allows(.setStatus(.close)) && !reading.allows(.releaseLead))
}

@Test func limitsCountUTF8Bytes() {
  #expect(TasksService.prefix("abc", bytes: 3) == "abc")
  #expect(TasksService.prefix("ééé", bytes: 5) == "éé")
  #expect(TasksService.prefix("👋🏽x", bytes: 4) == "")
  #expect(TasksService.prefix(String(repeating: "é", count: 200), bytes: 256).utf8.count == 256)
}

@Test func entriesMapCommentsAndEvents() throws {
  let json = #"""
    [{"entryId":"ent_1","atMs":10,"author":{"kind":"session","id":"conv-1"},"kind":"comment",
      "body":"Review passed.","bodyCut":true},
     {"entryId":"ent_2","atMs":20,"author":{"kind":"person","id":"p1"},"kind":"event",
      "event":{"change":"statusChanged","from":"working","to":"review"}},
     {"entryId":"ent_3","atMs":5,"author":{"kind":"person","id":"p1"},"kind":"event",
      "event":{"change":"opened","opened":{"title":"T","description":"","descriptionBytes":0,
       "status":"backlog","priority":"none","labels":[],"external":[]}}},
     {"entryId":"ent_4","atMs":30,"author":{"kind":"tracker","id":"github"},"kind":"event",
      "event":{"change":"somethingNew"}},
     {"entryId":"ent_5","atMs":40,"author":{"kind":"tracker","id":"github"},"kind":"event",
      "event":{"change":"linked","source":"github","reference":"nessalabs/nessa#12"}}]
    """#
  let entries = try JSONDecoder().decode([IssueEntryDTO].self, from: Data(json.utf8))
    .compactMap(\.entry)
  #expect(entries.map(\.id) == ["ent_1", "ent_2", "ent_3", "ent_5"])
  #expect(entries[0].content == .comment(body: "Review passed.", cut: true))
  #expect(entries[0].author.isAgent && entries[0].isComment)
  guard case .event(let moved) = entries[1].content else { Issue.record("not an event"); return }
  #expect(moved.change == .statusChanged && moved.status == .review)
  guard case .event(let opened) = entries[2].content else { Issue.record("not an event"); return }
  #expect(opened.status == .backlog)
  #expect(entries[3].author.kind == .tracker)
  guard case .event(let linked) = entries[3].content else { Issue.record("not an event"); return }
  #expect(linked.summary(name: { $0 }) == "linked nessalabs/nessa#12")
}

// MARK: The view model

private actor FakeTaskGateway: NessaTaskGateway {
  var tasks: [NessaTask]
  var refuse: NessaTaskRefusal?
  var abilities: NessaTaskAbilities = .all
  var followRefusal: NessaTaskRefusal?
  /// What a read answers with besides the task, oldest first.
  var entries: [NessaTaskEntry] = []
  var held = false
  private var waiting: [CheckedContinuation<Void, Never>] = []
  private(set) var calls: [String] = []
  private(set) var changes: AsyncThrowingStream<NessaTaskUpdate, Error>.Continuation?
  init(_ tasks: [NessaTask]) { self.tasks = tasks }

  func set(refuse: NessaTaskRefusal?) { self.refuse = refuse }
  func set(abilities: NessaTaskAbilities) { self.abilities = abilities }
  func set(followRefusal: NessaTaskRefusal?) { self.followRefusal = followRefusal }
  func set(entries: [NessaTaskEntry]) { self.entries = entries }
  func taskAbilities() -> NessaTaskAbilities { abilities }
  /// Calls starting with this wait while held; every call when nil.
  var heldPrefix: String?
  func hold(only prefix: String? = nil) {
    held = true
    heldPrefix = prefix
  }
  func release() {
    held = false
    for waiter in waiting { waiter.resume() }
    waiting.removeAll()
  }
  var waitingCount: Int { waiting.count }
  func push(_ changed: [NessaTask]) { changes?.yield(.changed(changed)) }
  func push(whole tasks: [NessaTask]) { changes?.yield(.whole(tasks)) }
  func end() { changes?.finish(throwing: NessaGatewayError.disconnected) }

  private func answer(_ call: String) async throws {
    calls.append(call)
    if held, heldPrefix.map(call.hasPrefix) ?? true { await withCheckedContinuation { waiting.append($0) } }
    if let refuse { throw refuse }
  }

  func followTasks(in projectID: String?) throws -> NessaTaskFeed {
    calls.append("follow")
    if let followRefusal { throw followRefusal }
    let (stream, continuation) = AsyncThrowingStream<NessaTaskUpdate, Error>.makeStream()
    changes = continuation
    return NessaTaskFeed(snapshot: tasks, changes: stream)
  }
  func readTask(_ id: String) async throws -> NessaTaskDetail {
    try await answer("read")
    guard let task = tasks.first(where: { $0.id == id }) else {
      throw NessaTaskRefusal(code: "issue_not_found")
    }
    return NessaTaskDetail(task: task, description: "Body", entries: entries)
  }
  func createTask(_ draft: NessaTaskDraft) async throws -> NessaTask {
    try await answer("create \(draft.trimmedTitle)")
    return NessaTask(
      id: "iss_new", number: 99, projectID: draft.projectID, title: draft.trimmedTitle,
      priority: draft.priority, createdBy: .init(kind: .person, id: "p"), createdAtMs: 0,
      updatedAtMs: 0, version: 1, changeSeq: 50)
  }
  func moveTask(_ task: NessaTask, by move: NessaTaskMove) async throws -> NessaTask {
    switch move {
    case .setStatus(let action): try await answer("move \(action.rawValue)")
    case .releaseLead: try await answer("move release")
    }
    var moved = task
    switch move {
    case .setStatus(.close): moved.status = .done
    case .setStatus(.park): moved.status = .backlog
    case .setStatus(.cancel): moved.status = .canceled
    default: moved.status = .todo
    }
    moved.version += 1
    moved.changeSeq += 10
    return moved
  }
  func setPriority(_ priority: NessaTaskPriority, of task: NessaTask) async throws -> NessaTask {
    try await answer("priority \(priority.rawValue)")
    var changed = task
    changed.priority = priority
    changed.changeSeq += 10
    return changed
  }
  func comment(_ body: String, on taskID: String) async throws -> NessaTaskCommentReceipt {
    try await answer("comment \(body)")
    return NessaTaskCommentReceipt(entryID: "ent_c", taskID: taskID, atMs: 1)
  }
}

@MainActor private func until(_ condition: () async -> Bool) async {
  for _ in 0..<500 {
    if await condition() { return }
    await Task.yield()
  }
  Issue.record("condition never held")
}

@Test @MainActor func watchLoadsAndAppliesLiveChanges() async {
  let gateway = FakeTaskGateway([task(1, .todo, seq: 1), task(2, .backlog, seq: 2)])
  let store = TasksViewModel(service: TasksService(gateway: gateway))
  let watching = Task { await store.watch() }
  await until { store.phase == .live }
  #expect(store.counts(projectID: nil)[.active] == 1)
  await gateway.push([task(1, .working, seq: 3), task(3, .todo, seq: 4)])
  await until { store.board[task(3, .todo).id] != nil }
  #expect(store.groups(tab: .active, query: "", projectID: nil).map(\.status) == [.working, .todo])
  await gateway.end()
  await watching.value
  guard case .offline = store.phase else {
    Issue.record("expected offline, got \(store.phase)")
    return
  }
  #expect(store.board[task(1, .todo).id]?.status == .working)
}

@Test @MainActor func statusShowsAtOnceAndSettlesOnTheAnswer() async {
  let gateway = FakeTaskGateway([task(1, .todo)])
  let store = TasksViewModel(service: TasksService(gateway: gateway))
  let watching = Task { await store.watch() }
  await until { store.phase == .live }
  let id = task(1, .todo).id
  await gateway.hold()
  let moving = Task { await store.setStatus(.done, of: id) }
  await until { await gateway.waitingCount == 1 }
  #expect(store.board[id]?.status == .done)
  await gateway.release()
  await moving.value
  #expect(store.board[id]?.status == .done)
  #expect(store.board[id]?.version == 2)
  #expect(await gateway.calls == ["follow", "move close"])
  watching.cancel()
}

@Test @MainActor func aRefusedStatusRollsBack() async {
  let gateway = FakeTaskGateway([task(1, .todo)])
  let store = TasksViewModel(service: TasksService(gateway: gateway))
  let watching = Task { await store.watch() }
  await until { store.phase == .live }
  let id = task(1, .todo).id
  await gateway.set(refuse: NessaTaskRefusal(code: "revision_moved"))
  await gateway.hold()
  let moving = Task { await store.setStatus(.backlog, of: id) }
  await until { await gateway.waitingCount == 1 }
  #expect(store.board[id]?.status == .backlog)
  await gateway.release()
  await moving.value
  #expect(store.board[id]?.status == .todo)
  #expect(store.error == TaskCopy.sentence(.stale))
  watching.cancel()
}

@Test @MainActor func aMoveOnlyALeadMakesIsNotSent() async {
  let gateway = FakeTaskGateway([task(1, .todo)])
  let store = TasksViewModel(service: TasksService(gateway: gateway))
  let watching = Task { await store.watch() }
  await until { store.phase == .live }
  await store.setStatus(.working, of: task(1, .todo).id)
  #expect(store.board[task(1, .todo).id]?.status == .todo)
  #expect(store.error != nil)
  #expect(await gateway.calls == ["follow"])
  watching.cancel()
}

@Test @MainActor func priorityRollsBackWhenRefused() async {
  let gateway = FakeTaskGateway([task(1, .todo, priority: .low)])
  let store = TasksViewModel(service: TasksService(gateway: gateway))
  let watching = Task { await store.watch() }
  await until { store.phase == .live }
  let id = task(1, .todo).id
  await store.setPriority(.urgent, of: id)
  #expect(store.board[id]?.priority == .urgent)
  await gateway.set(refuse: NessaTaskRefusal(code: nil))
  await store.setPriority(.high, of: id)
  #expect(store.board[id]?.priority == .urgent)
  #expect(store.error != nil)
  watching.cancel()
}

@Test @MainActor func createShowsAStandInThenTheTaskMade() async {
  let gateway = FakeTaskGateway([])
  let store = TasksViewModel(service: TasksService(gateway: gateway), newID: { "x" })
  let watching = Task { await store.watch() }
  await until { store.phase == .live }
  await gateway.hold()
  let draft = NessaTaskDraft(projectID: "default", title: "  Tasks on the phone ", priority: .high)
  let creating = Task { await store.create(draft) }
  await until { await gateway.waitingCount == 1 }
  #expect(store.board["pending-x"]?.title == "Tasks on the phone")
  #expect(store.board["pending-x"]?.number == 0)
  await gateway.release()
  let made = await creating.value
  #expect(made?.number == 99)
  #expect(store.board["pending-x"] == nil)
  #expect(store.board["iss_new"]?.priority == .high)
  #expect(await gateway.calls == ["follow", "create Tasks on the phone"])
  watching.cancel()
}

@Test @MainActor func aFreshReadKeepsWhatTheGatewayHasNotAnswered() async {
  let gateway = FakeTaskGateway([task(1, .todo, seq: 1), task(2, .todo, seq: 1)])
  let store = TasksViewModel(service: TasksService(gateway: gateway), newID: { "x" })
  let watching = Task { await store.watch() }
  await until { store.phase == .live }
  await gateway.hold()
  let creating = Task { await store.create(NessaTaskDraft(projectID: "default", title: "New")) }
  await until { await gateway.waitingCount == 1 }
  let first = task(1, .todo).id
  let raising = Task { await store.setPriority(.urgent, of: first) }
  await until { await gateway.waitingCount == 2 }
  await gateway.push(whole: [task(1, .todo, seq: 1), task(3, .todo, seq: 2)])
  await until { store.board[task(3, .todo).id] != nil }
  #expect(store.board["pending-x"]?.title == "New")
  #expect(store.board[first]?.priority == .urgent)
  #expect(store.board[task(2, .todo).id] == nil)
  await gateway.release()
  _ = await creating.value
  await raising.value
  #expect(store.board["pending-x"] == nil)
  watching.cancel()
}

@Test func aWholeReadDoesNotPutBackAnOlderTask() {
  var board = NessaTaskBoard([task(1, .done, seq: 5), task(2, .todo, seq: 1)])
  board.replace(with: [task(1, .todo, seq: 4), task(3, .todo, seq: 4)])
  #expect(board[task(1, .todo).id]?.status == .done)
  #expect(board[task(2, .todo).id] == nil && board[task(3, .todo).id] != nil)
}

@Test @MainActor func readingAPageKeepsAChangeStillWaitingForItsAnswer() async {
  let gateway = FakeTaskGateway([task(1, .todo, seq: 1)])
  let store = TasksViewModel(service: TasksService(gateway: gateway))
  let watching = Task { await store.watch() }
  await until { store.phase == .live }
  let id = task(1, .todo).id
  await gateway.hold(only: "priority")
  let raising = Task { await store.setPriority(.urgent, of: id) }
  await until { await gateway.waitingCount == 1 }
  await store.loadDetail(id)
  #expect(store.details[id]?.task.priority == .urgent)
  #expect(store.board[id]?.priority == .urgent)
  await gateway.release()
  await raising.value
  watching.cancel()
}

@Test @MainActor func anOlderPageReadKeepsWhatTheBoardAlreadyKnows() async {
  let gateway = FakeTaskGateway([task(1, .todo, seq: 1)])
  let store = TasksViewModel(service: TasksService(gateway: gateway))
  let watching = Task { await store.watch() }
  await until { store.phase == .live }
  let id = task(1, .todo).id
  await gateway.hold(only: "priority")
  let raising = Task { await store.setPriority(.urgent, of: id) }
  await until { await gateway.waitingCount == 1 }
  await gateway.push([task(1, .done, seq: 2)])
  await until { store.board[id]?.status == .done }
  await store.loadDetail(id)
  #expect(store.details[id]?.task == store.board[id])
  #expect(store.board[id]?.status == .done && store.board[id]?.priority == .urgent)
  await gateway.set(refuse: NessaTaskRefusal(code: "revision_moved"))
  await gateway.release()
  await raising.value
  #expect(store.details[id]?.task == store.board[id])
  #expect(store.board[id] == task(1, .done, seq: 2))
  watching.cancel()
}

@Test func eachWaitingChangeIsKeptUntilItsOwnAnswer() {
  let id = task(1, .todo).id
  var ledger = NessaTaskLedger()
  ledger.replace(with: [task(1, .todo, seq: 1)])
  let raising = ledger.begin(.priority(.urgent), on: id)
  let moving = ledger.begin(.status(.backlog), on: id)
  ledger.refuse(moving)
  ledger.replace(with: [task(1, .todo, seq: 1)])
  #expect(ledger.board[id]?.status == .todo && ledger.board[id]?.priority == .urgent)
  ledger.answer(raising, with: task(1, .todo, priority: .urgent, seq: 3))
  ledger.replace(with: [task(1, .todo, seq: 2)])
  #expect(ledger.board[id] == task(1, .todo, priority: .urgent, seq: 3))
}

@Test @MainActor func aRefusedChangeGoesBackOnThePageOfATaskNoLongerListed() async {
  let gateway = FakeTaskGateway([task(1, .todo, seq: 1)])
  let store = TasksViewModel(service: TasksService(gateway: gateway))
  let watching = Task { await store.watch() }
  await until { store.phase == .live }
  let id = task(1, .todo).id
  await store.loadDetail(id)
  await gateway.hold()
  let raising = Task { await store.setPriority(.urgent, of: id) }
  await until { await gateway.waitingCount == 1 }
  #expect(store.details[id]?.task.priority == .urgent)
  await gateway.push(whole: [])
  await until { store.board.isEmpty }
  await gateway.set(refuse: NessaTaskRefusal(code: "revision_moved"))
  await gateway.release()
  await raising.value
  #expect(store.details[id]?.task.priority == task(1, .todo).priority)
  watching.cancel()
}

@Test @MainActor func aFreshReadShowsOnAnOpenTaskEvenWhenItsPageCannotBeRead() async {
  let gateway = FakeTaskGateway([task(1, .todo, seq: 1)])
  let store = TasksViewModel(service: TasksService(gateway: gateway))
  let watching = Task { await store.watch() }
  await until { store.phase == .live }
  let id = task(1, .todo).id
  await store.loadDetail(id)
  await gateway.set(refuse: NessaTaskRefusal(code: "unavailable"))
  await gateway.push(whole: [task(1, .done, seq: 2)])
  await until { store.detailErrors[id] != nil }
  #expect(store.details[id]?.task.status == .done)
  watching.cancel()
}

@Test @MainActor func aRefusedCreateLeavesNothingBehind() async {
  let gateway = FakeTaskGateway([])
  let store = TasksViewModel(service: TasksService(gateway: gateway), newID: { "x" })
  let watching = Task { await store.watch() }
  await until { store.phase == .live }
  defer { watching.cancel() }
  await gateway.set(refuse: NessaTaskRefusal(code: "issue_not_permitted"))
  let made = await store.create(NessaTaskDraft(projectID: "default", title: "T"))
  #expect(made == nil)
  #expect(store.board.isEmpty)
  #expect(store.error?.contains("wasn't created") == true)
  #expect(await store.create(NessaTaskDraft(projectID: "default", title: "   ")) == nil)
}

@Test @MainActor func aBacklogDraftIsParkedOnceMade() async {
  let gateway = FakeTaskGateway([])
  let service = TasksService(gateway: gateway)
  let made = try? await service.create(
    NessaTaskDraft(projectID: "default", title: "Later", status: .backlog))
  #expect(made?.status == .backlog)
  #expect(await gateway.calls == ["create Later", "move park"])
}

@Test @MainActor func commentsShowAtOnceAndComeBackWhenRefused() async {
  let gateway = FakeTaskGateway([task(1, .todo)])
  let store = TasksViewModel(service: TasksService(gateway: gateway), newID: { "c" })
  let watching = Task { await store.watch() }
  await until { store.phase == .live }
  defer { watching.cancel() }
  let id = task(1, .todo).id
  await store.loadDetail(id)
  #expect(store.details[id]?.description == "Body")
  let me = NessaTaskActor(kind: .person, id: "you")
  await gateway.hold()
  let posting = Task { await store.comment(" Ship it ", on: id, author: me) }
  await until { await gateway.waitingCount == 1 }
  #expect(store.details[id]?.entries.map(\.id) == ["pending-c"])
  #expect(store.sendingComments == ["pending-c"])
  await gateway.release()
  #expect(await posting.value)
  #expect(store.details[id]?.entries.map(\.id) == ["ent_c"])
  #expect(store.details[id]?.entries.first?.content == .comment(body: "Ship it", cut: false))
  #expect(store.sendingComments.isEmpty)

  await gateway.set(refuse: NessaTaskRefusal(code: nil))
  #expect(await store.comment("Again", on: id, author: me) == false)
  #expect(store.details[id]?.entries.map(\.id) == ["ent_c"])
  #expect(store.error?.contains("wasn't posted") == true)
}

@Test @MainActor func anOpenTaskReadsAgainWhenItsTimelineMoves() async {
  let gateway = FakeTaskGateway([task(1, .todo)])
  let store = TasksViewModel(service: TasksService(gateway: gateway))
  let watching = Task { await store.watch() }
  await until { store.phase == .live }
  let id = task(1, .todo).id
  await store.loadDetail(id)
  #expect(await gateway.calls == ["follow", "read"])
  var commented = task(1, .todo, seq: 2)
  commented.entryCount = 1
  await gateway.push([commented])
  await until { await gateway.calls.count == 3 }
  #expect(store.details[id]?.task.changeSeq == 2)
  watching.cancel()
}

@Test @MainActor func aMacThatDoesNotAdvertiseTasksShowsNone() async {
  let gateway = FakeTaskGateway([task(1, .todo)])
  await gateway.set(abilities: [])
  let store = TasksViewModel(service: TasksService(gateway: gateway))
  #expect(!store.available)
  await store.follow(scope: 0, connected: true)
  #expect(store.phase == .unsupported)
  #expect(!store.available && store.board.isEmpty)
  #expect(await gateway.calls.isEmpty)
}

@Test @MainActor func aFollowTheMacDoesNotKnowIsAnOlderMacNotAnOutage() async {
  let gateway = FakeTaskGateway([task(1, .todo)])
  await gateway.set(followRefusal: NessaTaskRefusal(code: "not_supported"))
  let store = TasksViewModel(service: TasksService(gateway: gateway))
  await store.follow(scope: 0, connected: true)
  #expect(store.phase == .unsupported)
}

@Test @MainActor func actionsTheMacDoesNotOfferAreNotSent() async {
  let gateway = FakeTaskGateway([task(1, .todo), task(2, .working, lead: "t")])
  await gateway.set(abilities: [.follow, .read, .releaseLead])
  let store = TasksViewModel(service: TasksService(gateway: gateway))
  let watching = Task { await store.watch() }
  await until { store.phase == .live }
  defer { watching.cancel() }
  let todo = task(1, .todo)
  #expect(store.available)
  #expect(!store.canMove(todo, to: .done))
  #expect(store.canMove(task(2, .working, lead: "t"), to: .todo))
  await store.setStatus(.done, of: todo.id)
  #expect(store.error == TaskCopy.unsupported)
  #expect(await store.create(NessaTaskDraft(projectID: "default", title: "T")) == nil)
  await store.setPriority(.high, of: todo.id)
  #expect(await store.comment("Hi", on: todo.id, author: .init(kind: .person, id: "you")) == false)
  #expect(store.board[todo.id]?.status == .todo && store.board[todo.id]?.priority == NessaTaskPriority.none)
  #expect(await gateway.calls == ["follow"])
}

@Test @MainActor func anotherScopeStartsFromNothing() async {
  let gateway = FakeTaskGateway([task(1, .todo)])
  let store = TasksViewModel(service: TasksService(gateway: gateway))
  let watching = Task { await store.follow(scope: 1, connected: true) }
  await until { store.phase == .live }
  await store.loadDetail(task(1, .todo).id)
  #expect(store.details.count == 1)
  store.error = "old"
  store.enter(scope: 2)
  #expect(store.board.isEmpty && store.details.isEmpty && store.detailErrors.isEmpty)
  #expect(store.error == nil && store.phase == .idle && !store.available)
  // The old feed's frames no longer land.
  await gateway.push([task(5, .todo, seq: 9)])
  await watching.value
  #expect(store.board.isEmpty)
  // The same scope again keeps what it holds.
  await store.follow(scope: 2, connected: false)
  #expect(store.phase == .idle)
}

@Test @MainActor func leavingTheFeedIsNotTheMacStopping() async {
  let gateway = FakeTaskGateway([task(1, .todo)])
  let store = TasksViewModel(service: TasksService(gateway: gateway))
  let watching = Task { await store.watch() }
  await until { store.phase == .live }
  watching.cancel()
  await gateway.end()
  await watching.value
  #expect(store.phase == .live)
}

@Test @MainActor func aCommentAReadBroughtFirstShowsOnce() async {
  let gateway = FakeTaskGateway([task(1, .todo)])
  let store = TasksViewModel(service: TasksService(gateway: gateway), newID: { "c" })
  let watching = Task { await store.watch() }
  await until { store.phase == .live }
  defer { watching.cancel() }
  let id = task(1, .todo).id
  await store.loadDetail(id)
  await gateway.hold(only: "comment")
  let me = NessaTaskActor(kind: .person, id: "you")
  let posting = Task { await store.comment("Ship it", on: id, author: me) }
  await until { await gateway.waitingCount == 1 }
  // The comment is taken and the task's feed re-reads before the answer comes back.
  await gateway.set(entries: [
    NessaTaskEntry(
      id: "ent_c", atMs: 1, author: .init(kind: .person, id: "principal"),
      content: .comment(body: "Ship it", cut: false))
  ])
  await store.loadDetail(id)
  #expect(store.details[id]?.entries.map(\.id) == ["ent_c"])
  await gateway.release()
  #expect(await posting.value)
  #expect(store.details[id]?.entries.map(\.id) == ["ent_c"])
  #expect(store.sendingComments.isEmpty)
}

@Test func mockTasksCoverEveryTabAndChange() async throws {
  let mock = MockTaskGateway()
  let feed = await mock.followTasks(in: nil)
  let board = NessaTaskBoard(feed.snapshot)
  let counts = board.counts()
  #expect(counts[.active]! > 0 && counts[.backlog]! > 0 && counts[.done]! > 0)
  let led = try #require(feed.snapshot.first { $0.number == 211 })
  let detail = try await mock.readTask(led.id)
  #expect(detail.entries.contains { $0.isComment && $0.author.isAgent })
  #expect(detail.description.contains("- [x]"))
  let moved = try await mock.moveTask(led, by: .releaseLead)
  #expect(moved.status == .todo && moved.leadThreadID == nil)
  var changes = feed.changes.makeAsyncIterator()
  #expect(try await changes.next() == .changed([moved]))
  await #expect(throws: NessaTaskRefusal(code: "revision_moved")) {
    _ = try await mock.setPriority(.low, of: led)
  }
}

// MARK: Activity filter

@Test func activityShowsOnlyCommentsUntilAskedForEverything() {
  let owner = NessaTaskActor(kind: .person, id: "owner")
  let entries = [
    NessaTaskEntry(
      id: "e1", atMs: 1, author: owner, content: .event(NessaTaskEvent(change: .opened))),
    NessaTaskEntry(id: "c1", atMs: 2, author: owner, content: .comment(body: "First", cut: false)),
    NessaTaskEntry(
      id: "e2", atMs: 3, author: owner,
      content: .event(NessaTaskEvent(change: .statusChanged, from: "todo", to: "working"))),
    NessaTaskEntry(id: "c2", atMs: 4, author: owner, content: .comment(body: "Second", cut: true)),
  ]
  #expect(NessaTaskActivityFilter.initial == .comments)
  #expect(NessaTaskActivityFilter.initial.entries(entries).map(\.id) == ["c1", "c2"])
  #expect(NessaTaskActivityFilter.all.entries(entries).map(\.id) == ["e1", "c1", "e2", "c2"])
  #expect(NessaTaskActivityFilter.comments.entries(entries.filter { !$0.isComment }).isEmpty)
  #expect(NessaTaskActivityFilter.comments.note(isEmpty: true, moreEntries: false) == "No comments yet.")
  #expect(NessaTaskActivityFilter.comments.note(isEmpty: false, moreEntries: false) == nil)
  #expect(
    NessaTaskActivityFilter.comments.note(isEmpty: true, moreEntries: true)
      == "No recent comments. Earlier activity is on your Mac.")
  #expect(
    NessaTaskActivityFilter.all.note(isEmpty: false, moreEntries: true)
      == "Earlier activity is on your Mac.")
  #expect(NessaTaskActivityFilter.all.note(isEmpty: true, moreEntries: false) == "No activity yet.")
}

// MARK: Screen titles

@Test func everyScreenInTheStackHasANameForTheBackMenu() {
  #expect(NessaScreenTitle.home == "Home")
  #expect(NessaScreenTitle.chat("Release notes") == "Release notes")
  #expect(NessaScreenTitle.chat("  ") == NessaScreenTitle.chatFallback)
  #expect(NessaScreenTitle.task(task(7, .todo, title: "Ship tabs")) == "Ship tabs")
  #expect(NessaScreenTitle.task(task(7, .todo, title: " ")) == NessaScreenTitle.taskFallback)
  #expect(NessaScreenTitle.task(nil) == NessaScreenTitle.taskFallback)
}
