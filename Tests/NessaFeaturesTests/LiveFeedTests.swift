import Foundation
import Testing

@testable import NessaFeatures

private func data(_ string: String) -> Data { Data(string.utf8) }
private func view(_ position: Int, of chat: String = "chat", incarnation: String = "history") -> String {
  #"{"cursor":{"incarnation":"\#(incarnation)","position":"\#(position)"},"view":{"conversationId":"\#(chat)","messages":[],"permissions":[],"truncated":false}}"#
}
private func told(_ id: String, _ fields: String = "") -> Data {
  data(#"{"followId":"\#(id)"\#(fields.isEmpty ? "" : ",")\#(fields)}"#)
}
private typealias Updates = AsyncThrowingStream<ConversationUpdate, Error>
/// One follow the gateway was asked for, and the name it was given.
private func followingChat(
  _ follows: inout GatewayFollows, token: String = "chat", shown: ConversationCursor? = nil
) throws -> (Updates, String) {
  let (stream, continuation) = Updates.makeStream(bufferingPolicy: .bufferingNewest(1))
  follows.begin(
    token, method: "conversation.followView", params: .init(conversationId: "chat"), slot: "chat",
    reader: ChatFollowReader(conversationID: "chat", shown: shown, continuation: continuation))
  let asked = follows.ask(token)
  return (stream, try #require(asked).params.followId)
}
private func followingList(_ follows: inout GatewayFollows) throws -> (Updates, String) {
  let (stream, continuation) = Updates.makeStream(bufferingPolicy: .bufferingNewest(1))
  follows.begin(
    "list", method: "conversation.followList", params: .init(), slot: "list",
    reader: ChatListFollowReader(continuation: continuation))
  let asked = follows.ask("list")
  return (stream, try #require(asked).params.followId)
}
@Test func cursorRejectsNoncanonicalOrOverflowingPositions() throws {
  for value in ["", "01", "-1", "+1", "1.0", "18446744073709551616", "١"] {
    #expect(throws: NessaGatewayError.self) {
      try ConversationCursor(incarnation: "a", position: value)
    }
  }
  #expect(
    try ConversationCursor(incarnation: "a", position: "18446744073709551615").offset == UInt64.max)
}
@Test func whatIsToldBeforeTheAnswerIsKeptAndABurstIsBounded() async throws {
  var follows = GatewayFollows()
  let (stream, id) = try followingChat(&follows)
  for index in 1...1000 {
    #expect(follows.receive("follows.changed", payload: told(id, #""whole":true,"change":\#(view(index))"#)) == .taken)
  }
  var iterator = stream.makeAsyncIterator()
  guard case .view(let cursor, _) = try await iterator.next() else {
    Issue.record("Expected the newest view")
    return
  }
  #expect(cursor.offset == 1000)
  follows.finishAll(NessaGatewayError.disconnected)
}
@Test func aFollowThatWasLeftIgnoresWhatIsStillTold() async throws {
  var follows = GatewayFollows()
  let (first, old) = try followingChat(&follows, token: "old")
  #expect(follows.holding("chat") == ["old"])
  #expect(follows.leave("old") == old)
  #expect(follows.leave("old") == nil)
  let (second, new) = try followingChat(&follows, token: "new")
  #expect(follows.receive("follows.changed", payload: told(old, #""change":\#(view(999))"#)) == .taken)
  #expect(follows.receive("follows.changed", payload: told(new, #""change":\#(view(2))"#)) == .taken)
  var iterator = second.makeAsyncIterator()
  guard case .view(let cursor, _) = try await iterator.next() else {
    Issue.record("Expected the view of the follow that is open")
    return
  }
  #expect(cursor.offset == 2)
  var left = first.makeAsyncIterator()
  #expect(try await left.next() == nil)
  follows.finishAll(NessaGatewayError.disconnected)
}
@Test func aForeignViewEndsOnlyItsOwnFollow() async throws {
  var follows = GatewayFollows()
  let (chat, chatID) = try followingChat(&follows)
  let (list, listID) = try followingList(&follows)
  #expect(
    follows.receive(
      "follows.changed", payload: told(chatID, #""change":\#(view(1, of: "foreign"))"#))
      == .stop(followID: chatID))
  #expect(follows.receive("follows.changed", payload: told(listID, #""whole":true"#)) == .taken)
  var failed = chat.makeAsyncIterator()
  await #expect(throws: NessaGatewayError.self) { _ = try await failed.next() }
  var good = list.makeAsyncIterator()
  guard case .list(let whole) = try await good.next() else {
    Issue.record("The list should go on")
    return
  }
  #expect(whole.complete && whole.conversations.isEmpty)
  follows.finishAll(NessaGatewayError.disconnected)
}
@Test func aRefusalAndALostConnectionEndTheirFollows() async throws {
  var follows = GatewayFollows()
  let (stream, id) = try followingChat(&follows)
  let refused = told(id, #""again":false,"refusal":{"code":"forbidden"}"#)
  #expect(follows.receive("follows.ended", payload: refused) == .taken)
  var iterator = stream.makeAsyncIterator()
  do {
    _ = try await iterator.next()
    Issue.record("Expected a refusal")
  } catch let ended as ConversationFeedEnded {
    #expect(ended.code == "forbidden")
  }
  let (list, _) = try followingList(&follows)
  follows.finishAll(NessaGatewayError.disconnected)
  var waiting = list.makeAsyncIterator()
  await #expect(throws: NessaGatewayError.self) { _ = try await waiting.next() }
  #expect(follows.count == 0)
}
@Test func aFollowEndedForAWhileAsksAgainFromItsPlaceAfterAGrowingPause() throws {
  var follows = GatewayFollows()
  var (_, id) = try followingList(&follows)
  _ = follows.receive("follows.changed", payload: told(id, #""whole":true,"place":"p1""#))
  var pauses: [Duration] = []
  for _ in 0..<8 {
    guard
      case .again(let token, let pause) = follows.receive(
        "follows.ended", payload: told(id, #""again":true"#))
    else {
      Issue.record("Expected to follow again")
      return
    }
    #expect(token == "list")
    pauses.append(pause)
    let asked = follows.ask(token)
    let next = try #require(asked).params
    #expect(next.after == "p1" && next.followId != id)
    id = next.followId
  }
  #expect(pauses.first == .milliseconds(250) && pauses[1] == .milliseconds(500))
  #expect(pauses.last == .seconds(10))
}
@Test func anUnfinishedViewIsShownOnlyUntilAWholeOneWas() async throws {
  var follows = GatewayFollows()
  let (stream, id) = try followingChat(&follows)
  var views = stream.makeAsyncIterator()
  let unfinished = told(id, #""whole":true,"more":true,"change":\#(view(500))"#)
  _ = follows.receive("follows.changed", payload: unfinished)
  guard case .view(let first, _) = try await views.next() else { return }
  #expect(first.isUnfinished)
  _ = follows.receive("follows.changed", payload: told(id, #""change":\#(view(64))"#))
  _ = follows.receive("follows.changed", payload: unfinished)
  guard case .view(let whole, _) = try await views.next() else { return }
  #expect(whole.offset == 64)
  let (again, next) = try followingChat(&follows, token: "again", shown: whole)
  _ = follows.receive("follows.changed", payload: told(next, #""more":true,"change":\#(view(500))"#))
  _ = follows.receive("follows.changed", payload: told(next, #""change":\#(view(65))"#))
  var later = again.makeAsyncIterator()
  guard case .view(let newest, _) = try await later.next() else { return }
  #expect(newest.offset == 65)
  follows.finishAll(NessaGatewayError.disconnected)
}
@Test func anUnfinishedViewNeverReplacesARestoredChat() async throws {
  let (stream, continuation) = AsyncThrowingStream<ConversationUpdate, Error>.makeStream()
  var reader = ChatFollowReader(
    conversationID: "chat", shown: .restored, continuation: continuation)
  try reader.take(data(view(1)), starts: true, more: true)
  try reader.take(data(view(2)), starts: true, more: false)
  reader.finish(nil)
  var positions: [String] = []
  for try await update in stream {
    if case .view(let cursor, _) = update { positions.append(cursor.position) }
  }
  #expect(positions == ["2"])
}

@Test @MainActor func mockLiveFeedUpdatesTheVisibleThreadWithoutPolling() async throws {
  let repository = MockRepository()
  let model = NessaDependencies.development(repository: repository).makeMessagesViewModel()
  await model.connect(address: "mock://feeds", credential: "", instance: "test")
  let id = try #require(await model.create())
  let watch = Task { await model.watchConversation(id) }
  defer { watch.cancel() }
  let execution = try await repository.send("Live event", conversationID: id)
  for _ in 0..<2000 {
    if model.views[id]?.messages.last?.id == execution { break }
    await Task.yield()
  }
  #expect(model.views[id]?.messages.last?.userText == "Live event")
  #expect(model.views[id]?.messages.last?.status == "running")
}

private actor ScriptedFeedRepository: MessagingRepository, ConversationFollowing {
  private let base = MockRepository()
  private let batches: [[ConversationUpdate]]
  private let refusal: String?
  private var calls: [ConversationCursor?] = []
  var requested: [ConversationCursor?] { calls }
  init(batches: [[ConversationUpdate]], refusal: String? = nil) {
    self.batches = batches
    self.refusal = refusal
  }
  func follow(_ id: String?, after: ConversationCursor?) -> AsyncThrowingStream<
    ConversationUpdate, Error
  > {
    let index = calls.count
    calls.append(after)
    return AsyncThrowingStream { continuation in
      for update in batches[min(index, batches.count - 1)] { continuation.yield(update) }
      if let refusal {
        continuation.finish(throwing: ConversationFeedEnded(code: refusal))
      } else {
        continuation.finish()
      }
    }
  }
  func connect(address: String, credential: String, instance: String) async throws {
    await base.connect(address: address, credential: credential, instance: instance)
  }
  func list() async throws -> NessaConversationList { try await base.list() }
  func read(_ id: String) async throws -> NessaConversationView { try await base.read(id) }
  func create(agent: String?, model: String?) async throws -> String {
    try await base.create(agent: agent, model: model)
  }
  func send(_ text: String, attachments: [DraftAttachment], conversationID: String) async throws
    -> String
  {
    try await base.send(text, attachments: attachments, conversationID: conversationID)
  }
  func delete(_ id: String) async throws { try await base.delete(id) }
  func listArchived() async throws -> NessaConversationList { try await base.listArchived() }
  func setArchived(_ archived: Bool, conversationID: String) async throws {
    try await base.setArchived(archived, conversationID: conversationID)
  }
  func answer(_ permission: NessaPermission, option: NessaPermission.Option, conversationID: String)
    async throws
  {
    try await base.answer(permission, option: option, conversationID: conversationID)
  }
  func disconnect() async { await base.disconnect() }
}
private actor AppliedCursors {
  var values: [ConversationCursor] = []
  func append(_ update: ConversationUpdate) {
    if case .view(let cursor, _) = update { values.append(cursor) }
  }
}
private func publication(_ position: String, incarnation: String = "history", id: String = "chat")
  throws -> ConversationUpdate
{
  .view(
    try ConversationCursor(incarnation: incarnation, position: position),
    NessaConversationView(
      conversationId: id, messages: [], permissions: [], truncated: false,
      interactionViewError: nil, runtime: nil))
}
@Test func watchDiscardsOlderSameIncarnationButAcceptsAReplacementHistory() async throws {
  let source = try ScriptedFeedRepository(batches: [
    [
      publication("10"), publication("9"),
      publication("11"), publication("1", incarnation: "replacement"),
    ]
  ])
  let applied = AppliedCursors()
  try await MessagingService(repository: source).watch("chat") { await applied.append($0) }
  #expect(await applied.values.map(\.position) == ["10", "11", "1"])
}
@Test func aRefusedFeedIsNotAskedForAgain() async throws {
  let refused = ScriptedFeedRepository(batches: [[]], refusal: "forbidden")
  await #expect(throws: ConversationFeedEnded.self) {
    try await MessagingService(repository: refused).watch("chat") { _ in
      Issue.record("Refused feed delivered")
    }
  }
  #expect(await refused.requested.count == 1)
}
@Test func customFeedCannotApplyForeignConversation() async throws {
  let source = try ScriptedFeedRepository(batches: [[publication("1", id: "other")]])
  await #expect(throws: NessaGatewayError.self) {
    try await MessagingService(repository: source).watch("chat") { _ in
      Issue.record("Foreign publication applied")
    }
  }
}
@Test func theListFoldsRowsWhatRunsAndWhatIsShared() async throws {
  var follows = GatewayFollows()
  let (list, id) = try followingList(&follows)
  func row(_ id: String, _ at: Int) -> String {
    #"{"conversationId":"\#(id)","title":null,"preview":null,"createdAtMs":1,"updatedAtMs":\#(at),"archived":false}"#
  }
  func shared(_ id: String, _ at: Int) -> String {
    #"{"conversationId":"\#(id)","title":null,"preview":null,"createdAtMs":1,"updatedAtMs":\#(at),"running":false,"archived":false}"#
  }
  func tell(_ change: String, whole: Bool = false, more: Bool = false) {
    let flags = (whole ? #""whole":true,"# : "") + (more ? #""more":true,"# : "")
    #expect(
      follows.receive("follows.changed", payload: told(id, #"\#(flags)"change":\#(change)"#))
        == .taken)
  }
  var lists = list.makeAsyncIterator()
  func ids(_ update: ConversationUpdate?) -> [String] {
    guard case .list(let list) = update else { return [] }
    return list.conversations.map(\.conversationId)
  }
  tell(#"{"rows":[\#(row("a", 1))]}"#, whole: true, more: true)
  tell(#"{"rows":[\#(row("b", 2))]}"#, more: true)
  tell(
    #"{"live":{"part":0,"of":1,"serverNowMs":5,"conversations":[{"conversationId":"a","running":true}]}}"#)
  guard case .list(let first) = try await lists.next() else {
    Issue.record("A fresh start gives its whole list")
    return
  }
  #expect(first.conversations.map(\.conversationId) == ["b", "a"])
  #expect(first.conversations.map(\.running) == [false, true])
  tell(#"{"shared":{"part":0,"of":2,"complete":true,"conversations":[\#(shared("a", 9))]}}"#, more: true)
  tell(#"{"shared":{"part":1,"of":2,"complete":true,"conversations":[\#(shared("c", 3))]}}"#)
  #expect(try await ids(lists.next()) == ["c", "b", "a"])
  tell(#"{"shared":{"part":0,"of":1,"complete":false,"conversations":[\#(shared("d", 4))]}}"#)
  #expect(try await ids(lists.next()) == ["d", "c", "b", "a"])
  tell(#"{"removed":"b"}"#)
  #expect(try await ids(lists.next()) == ["d", "c", "a"])
  tell(#"{"rows":[\#(row("e", 5))]}"#, whole: true)
  #expect(try await ids(lists.next()) == ["a", "e", "d", "c"])
  follows.finishAll(NessaGatewayError.disconnected)
}
