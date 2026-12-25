import Observation
import Combine
import Foundation
import Testing

@testable import NessaFeatures

private actor DelayedRepository: MessagingRepository {
  private var reads: [CheckedContinuation<NessaConversationView, Error>?] = []
  var readCount: Int { reads.count }
  private(set) var totalReadCount = 0
  private var readWaiters: [(Int, CheckedContinuation<Void, Never>)] = []
  private var lists: [CheckedContinuation<NessaConversationList, Error>?] = []
  private var listWaiters: [(Int, CheckedContinuation<Void, Never>)] = []
  private var delayLists = false
  private var failList = false
  func rejectLists() { failList = true }
  private var sends: [CheckedContinuation<Void, Error>] = []
  private var sendWaiter: CheckedContinuation<Void, Never>?
  private var immediateRead: NessaConversationView?
  func useImmediateRead(_ view: NessaConversationView) { immediateRead = view }
  /// Answers reads of these chats at once, each with its own view.
  private var immediateReads: [String: NessaConversationView] = [:]
  func useImmediateReads(_ views: [String: NessaConversationView]) { immediateReads = views }
  func waitForSend() async {
    if !sends.isEmpty { return }
    await withCheckedContinuation { sendWaiter = $0 }
  }
  func finishSend(_ result: Result<Void, Error>) { sends.removeFirst().resume(with: result) }

  func connect(address: String, credential: String, instance: String) {}
  func disconnect() {}
  func create(agent: String?, model: String?) -> String { "created" }
  func send(_ text: String, attachments: [DraftAttachment], conversationID: String) async throws
    -> String
  {
    try await withCheckedThrowingContinuation { continuation in
      sends.append(continuation)
      sendWaiter?.resume()
      sendWaiter = nil
    }
    return "sent"
  }
  func delete(_ conversationID: String) {}
  func listArchived() -> NessaConversationList { .init(conversations: [], complete: true) }
  func setArchived(_ archived: Bool, conversationID: String) {}
  func answer(_ permission: NessaPermission, option: NessaPermission.Option, conversationID: String)
  {}
  func list() async throws -> NessaConversationList {
    if failList { throw NessaGatewayError.rejected("Unavailable") }
    if !delayLists { return NessaConversationList(conversations: [], complete: true) }
    return try await withCheckedThrowingContinuation { continuation in
      lists.append(continuation)
      for waiter in listWaiters where lists.count >= waiter.0 { waiter.1.resume() }
      listWaiters.removeAll { lists.count >= $0.0 }
    }
  }
  func read(_ id: String) async throws -> NessaConversationView {
    totalReadCount += 1
    if let view = immediateReads[id] { return view }
    if let immediateRead { return immediateRead }
    return try await withCheckedThrowingContinuation { continuation in
      reads.append(continuation)
      for waiter in readWaiters where reads.count >= waiter.0 { waiter.1.resume() }
      readWaiters.removeAll { reads.count >= $0.0 }
    }
  }
  func waitForReads(_ count: Int) async {
    if reads.count >= count { return }
    await withCheckedContinuation { readWaiters.append((count, $0)) }
  }
  func beginDelayedLists() { delayLists = true }
  func waitForLists(_ count: Int) async {
    if lists.count >= count { return }
    await withCheckedContinuation { listWaiters.append((count, $0)) }
  }
  func finishRead(_ index: Int, result: Result<NessaConversationView, Error>) {
    reads[index]?.resume(with: result)
    reads[index] = nil
  }
  func finishList(_ index: Int, id: String) {
    lists[index]?.resume(
      returning: NessaConversationList(
        conversations: [
          NessaConversation(
            conversationId: id, title: id, preview: nil, updatedAtMs: 0, running: false)
        ], complete: true))
    lists[index] = nil
  }
}

@Test @MainActor
func staleReadFailureCannotDisconnectAfterNewerSuccessfulRead() async {
  let repository = DelayedRepository()
  let model = MessagesViewModel(
    service: MessagingService(repository: repository),
    credentials: InMemoryCredentialStore(), preferences: InMemoryChatPreferences())
  await model.connect(address: "mock://concurrency", credential: "", instance: "test")
  let old = Task { await model.refresh("thread") }
  await repository.waitForReads(1)
  let latest = Task { await model.refresh("thread") }
  await repository.waitForReads(2)
  let thread = NessaConversationView(
    conversationId: "thread", messages: [], permissions: [],
    truncated: false, interactionViewError: nil, runtime: nil)
  await repository.finishRead(1, result: .success(thread))
  await latest.value
  await repository.finishRead(0, result: .failure(NessaGatewayError.disconnected))
  await old.value
  #expect(model.connected)
  #expect(model.error == nil)
  #expect(model.views["thread"] == thread)
}

@Test @MainActor
func olderInboxResponseCannotHideNewConversation() async throws {
  let repository = DelayedRepository()
  let model = MessagesViewModel(
    service: MessagingService(repository: repository),
    credentials: InMemoryCredentialStore(), preferences: InMemoryChatPreferences())
  await model.connect(address: "mock://concurrency", credential: "", instance: "test")
  await repository.beginDelayedLists()
  let old = Task { try await model.refreshList() }
  await repository.waitForLists(1)
  let latest = Task { try await model.refreshList() }
  await repository.waitForLists(2)
  await repository.finishList(1, id: "created")
  try await latest.value
  await repository.finishList(0, id: "old")
  try await old.value
  #expect(model.conversations.map(\.id) == ["created"])
}

@Test @MainActor
func deletionInvalidatesPendingInboxThreadAndPreview() async throws {
  let repository = DelayedRepository()
  let model = MessagesViewModel(
    service: MessagingService(repository: repository),
    credentials: InMemoryCredentialStore(), preferences: InMemoryChatPreferences())
  await model.connect(address: "mock://deletion", credential: "", instance: "test")
  model.conversations = [
    NessaConversation(
      conversationId: "thread", title: "thread", preview: nil,
      updatedAtMs: 0, running: false)
  ]
  await repository.beginDelayedLists()
  let list = Task { try await model.refreshList() }
  let read = Task { await model.refresh("thread") }
  let preview = Task { await model.loadPreview("thread") }
  await repository.waitForLists(1)
  await repository.waitForReads(2)
  await model.deleteConversation(for: "thread")
  await repository.finishList(0, id: "thread")
  let thread = NessaConversationView(
    conversationId: "thread", messages: [], permissions: [],
    truncated: false, interactionViewError: nil, runtime: nil)
  await repository.finishRead(0, result: .success(thread))
  await repository.finishRead(1, result: .success(thread))
  try await list.value
  await read.value
  await preview.value
  #expect(model.conversations.isEmpty)
  #expect(model.views["thread"] == nil)
  #expect(model.previewState(for: "thread") == .unavailable)
}

@Test @MainActor
func staleSendCompletionCannotMutateReplacementSession() async {
  let repository = DelayedRepository()
  let model = MessagesViewModel(
    service: MessagingService(repository: repository),
    credentials: InMemoryCredentialStore(), preferences: InMemoryChatPreferences())
  await model.connect(address: "mock://first", credential: "", instance: "test")
  let send = Task {
    await model.send(
      "hello",
      reply: MessageReply(id: "original", author: "Agent", text: "Original"), to: "first-thread")
  }
  await repository.waitForSend()
  await model.connect(address: "mock://second", credential: "", instance: "test")
  await repository.finishSend(.success(()))
  #expect(await send.value)
  #expect(model.views.isEmpty)
  #expect(model.error == nil)
  #expect(model.connected)
  #expect(!model.sending)
  #expect(model.replyTargets.isEmpty)
}

@Test @MainActor
func creationNavigatesAfterAcknowledgementWithoutWaitingForAnEmptyRead() async {
  let repository = DelayedRepository()
  let model = MessagesViewModel(
    service: MessagingService(repository: repository),
    credentials: InMemoryCredentialStore(), preferences: InMemoryChatPreferences())
  await model.connect(address: "mock://creation", credential: "", instance: "test")
  let id = await model.create(agent: "agent")
  #expect(id == "created")
  #expect(await repository.readCount == 0)
  #expect(model.views["created"]?.messages.isEmpty == true)
  #expect(model.agentID(for: "created") == "agent")
  #expect(!model.busy)
}

@Test @MainActor
func unchangedPollDoesNotPublishScreenUpdates() async throws {
  let repository = DelayedRepository()
  let model = MessagesViewModel(
    service: MessagingService(repository: repository),
    credentials: InMemoryCredentialStore(), preferences: InMemoryChatPreferences())
  await model.connect(address: "mock://poll", credential: "", instance: "test")
  await repository.useImmediateRead(
    NessaConversationView(
      conversationId: "thread", messages: [],
      permissions: [], truncated: false, interactionViewError: nil, runtime: nil))
  await model.refresh("thread")
  let updates = ObservationCounter()
  withObservationTracking {
    _ = (
      model.conversations, model.views, model.reactions, model.replyTargets,
      model.connected, model.busy, model.error, model.listComplete, model.channels,
      model.agentProfiles, model.waitingReviews, model.reconnecting,
      model.connectionRevision, model.pendingCommands
    )
  } onChange: {
    updates.count += 1
  }
  await model.refresh("thread")
  try await model.refreshList()
  #expect(updates.count == 0)
}

private final class ObservationCounter: @unchecked Sendable {
  var count = 0
}

private final class RecordingCredentials: NessaCredentialStoring, @unchecked Sendable {
  private let lock = NSLock()
  private var value: String?
  func load() -> String? { lock.withLock { value } }
  func save(_ credential: String) { lock.withLock { value = credential } }
}

@Test @MainActor
func failedReconnectKeepsCredentialAndClearsPreviousInbox() async throws {
  let repository = DelayedRepository()
  let credentials = RecordingCredentials()
  let model = MessagesViewModel(
    service: MessagingService(repository: repository),
    credentials: credentials, preferences: InMemoryChatPreferences())
  await model.connect(address: "mock://first", credential: "first", instance: "test")
  model.conversations = [
    NessaConversation(
      conversationId: "thread", title: "thread", preview: nil,
      updatedAtMs: 0, running: false)
  ]
  model.togglePin("thread")
  await repository.rejectLists()
  await model.connect(address: "mock://second", credential: "second", instance: "test")
  #expect(!model.connected)
  #expect(model.conversations.isEmpty)
  #expect(model.pinnedChats.isEmpty)
  #expect(credentials.load() == "first")
  #expect(model.error != nil)
}

@Test @MainActor
func staleSendFailureCannotPublishErrorInReplacementSession() async {
  let repository = DelayedRepository()
  let model = MessagesViewModel(
    service: MessagingService(repository: repository),
    credentials: InMemoryCredentialStore(), preferences: InMemoryChatPreferences())
  await model.connect(address: "mock://first", credential: "", instance: "test")
  let send = Task { await model.send("hello", to: "first-thread") }
  await repository.waitForSend()
  await model.connect(address: "mock://second", credential: "", instance: "test")
  await repository.finishSend(.failure(NessaGatewayError.disconnected))
  #expect(await send.value == false)
  #expect(model.error == nil)
  #expect(model.connected)
}

private func previewThread(_ text: String? = nil) -> NessaConversationView {
  NessaConversationView(
    conversationId: "thread",
    messages: text.map {
      [NessaTurn(executionId: "turn", userText: $0, status: "done", error: nil, parts: [])]
    } ?? [],
    permissions: [], truncated: false, interactionViewError: nil, runtime: nil)
}
@MainActor private func previewModel(_ repository: DelayedRepository, alias: Bool = false) async
  -> MessagesViewModel
{
  let preferences = InMemoryChatPreferences()
  if alias {
    preferences.save(["codex": "thread"], forKey: "nessa.agentThreads.mock://preview:test")
  }
  let model = MessagesViewModel(
    service: MessagingService(repository: repository),
    credentials: InMemoryCredentialStore(), preferences: preferences)
  await model.connect(address: "mock://preview", credential: "", instance: "test")
  model.conversations = [
    NessaConversation(
      conversationId: "thread", title: "thread", preview: nil, updatedAtMs: 0, running: false)
  ]
  return model
}
@Test @MainActor func loadedAndOfflinePreviewsReuseHistoryWithoutReadingAgain() async {
  let repository = DelayedRepository()
  let model = await previewModel(repository)
  let view = previewThread("Already loaded")
  await repository.useImmediateRead(view)
  await model.refresh("thread")
  #expect(await repository.totalReadCount == 1)
  #expect(model.previewState(for: "thread") == .available(view))
  await model.loadPreview("thread")
  #expect(await repository.totalReadCount == 1)
  await model.suspendConnection()
  await model.loadPreview("thread")
  #expect(model.previewState(for: "thread") == .available(view))
  #expect(await repository.totalReadCount == 1)
}
@Test @MainActor func emptyAndRefusedPreviewReadsSettleInsteadOfLoadingForever() async {
  for fails in [false, true] {
    let repository = DelayedRepository()
    let model = await previewModel(repository)
    let pending = Task { await model.loadPreview("thread") }
    await repository.waitForReads(1)
    #expect(model.previewState(for: "thread") == .loading)
    await repository.finishRead(
      0, result: fails ? .failure(NessaGatewayError.disconnected) : .success(previewThread()))
    await pending.value
    #expect(model.previewState(for: "thread") == (fails ? .unavailable : .empty))
    #expect(model.connected)
    #expect(model.error == nil)
    if !fails {
      await model.loadPreview("thread")
      #expect(await repository.totalReadCount == 1)
    }
  }
}
@Test @MainActor func previewAliasesShareReadAndObserverCancellationDoesNotCancelOwner() async {
  let repository = DelayedRepository()
  let model = await previewModel(repository, alias: true)
  let first = Task { await model.loadPreview("codex") }
  await repository.waitForReads(1)
  let second = Task { await model.loadPreview("thread") }
  await Task.yield()
  #expect(model.previewState(for: "codex") == .loading)
  #expect(model.previewState(for: "thread") == .loading)
  #expect(await repository.totalReadCount == 1)
  first.cancel()
  let view = previewThread("Shared")
  await repository.finishRead(0, result: .success(view))
  await first.value
  await second.value
  #expect(model.previewState(for: "codex") == .available(view))
  #expect(model.previewState(for: "thread") == .available(view))
}
@Test @MainActor func newerConversationWinsOverLatePreviewResponse() async {
  let repository = DelayedRepository()
  let model = await previewModel(repository)
  let old = Task { await model.loadPreview("thread") }
  await repository.waitForReads(1)
  let current = Task { await model.refresh("thread") }
  await repository.waitForReads(2)
  let latest = previewThread("Latest")
  await repository.finishRead(1, result: .success(latest))
  await current.value
  #expect(model.previewState(for: "thread") == .available(latest))
  await repository.finishRead(0, result: .success(previewThread("Stale")))
  await old.value
  #expect(model.previewState(for: "thread") == .available(latest))
}
@Test @MainActor func oldPreviewCleanupCannotClearReplacementReadAcrossReconnect() async {
  let repository = DelayedRepository()
  let model = await previewModel(repository)
  let old = Task { await model.loadPreview("thread") }
  await repository.waitForReads(1)
  await model.connect(address: "mock://preview", credential: "", instance: "test")
  model.conversations = [
    NessaConversation(
      conversationId: "thread", title: "thread", preview: nil, updatedAtMs: 0, running: false)
  ]
  let current = Task { await model.loadPreview("thread") }
  await repository.waitForReads(2)
  await repository.finishRead(0, result: .success(previewThread("Obsolete")))
  await old.value
  #expect(model.previewState(for: "thread") == .loading)
  await repository.finishRead(1, result: .success(previewThread("Replacement")))
  await current.value
  #expect(model.previewState(for: "thread") == .available(previewThread("Replacement")))
}
@Test @MainActor func suspensionEndsPreviewLoadingAndRejectsItsLateRead() async {
  let repository = DelayedRepository()
  let model = await previewModel(repository)
  let pending = Task { await model.loadPreview("thread") }
  await repository.waitForReads(1)
  await model.suspendConnection()
  #expect(model.previewState(for: "thread") == .unavailable)
  await repository.finishRead(0, result: .success(previewThread("Late")))
  await pending.value
  #expect(model.previewState(for: "thread") == .unavailable)
}
@Test @MainActor func automaticConnectionLossReleasesObsoletePreviewOwnership() async {
  let repository = DelayedRepository()
  let model = await previewModel(repository)
  let preview = Task { await model.loadPreview("thread") }
  await repository.waitForReads(1)
  let failing = Task { await model.refresh("thread") }
  await repository.waitForReads(2)
  await repository.finishRead(1, result: .failure(NessaGatewayError.disconnected))
  await failing.value
  #expect(!model.connected)
  #expect(model.previewState(for: "thread") == .unavailable)
  // A later ready publication may permit a fresh read without joining the old token.
  model.connected = true
  let replacement = Task { await model.loadPreview("thread") }
  await repository.waitForReads(3)
  await repository.finishRead(0, result: .success(previewThread("Old connection")))
  await preview.value
  #expect(model.previewState(for: "thread") == .loading)
  await repository.finishRead(2, result: .success(previewThread("New connection")))
  await replacement.value
  #expect(model.previewState(for: "thread") == .available(previewThread("New connection")))
}
@Test @MainActor func deletingAnAliasedChatClearsItsPreferences() async {
  let repository = DelayedRepository()
  let model = await previewModel(repository, alias: true)
  model.togglePin("codex")
  model.markUnread("codex")
  model.toggleAlerts("codex")
  await model.deleteConversations(["thread"])
  #expect(!model.hasConversation("codex"))
  #expect(!model.isPinned("codex"))
  #expect(!model.unreadChats.contains("codex"))
  #expect(!model.mutedChats.contains("codex"))
}

@Test func concurrentHandshakesForSameGatewayIDAdmitExactlyOneEntry() async {
  for iteration in 0..<25 {
    let registry = GatewayRegistry()
    let macA = LinkedDesktop(
      id: UUID(), name: "Studio A", gateway: "nk-a", address: "", receiver: "r1",
      linkedAtMs: 1_000, relay: "relay.nessa.dev:443", fingerprint: "AAAA", nativeKey: "nk-a")
    let macB = LinkedDesktop(
      id: UUID(), name: "Studio B", gateway: "nk-b", address: "", receiver: "r2",
      linkedAtMs: 2_000, relay: "relay.nessa.dev:443", fingerprint: "BBBB", nativeKey: "nk-b")
    let keyA = GatewayEntryKey(macA.id)
    let keyB = GatewayEntryKey(macB.id)
    await registry.register(key: keyA, source: .accountMac(macA))
    await registry.register(key: keyB, source: .accountMac(macB))

    let reported = "gw-shared-\(iteration)"
    let results = await withTaskGroup(of: (GatewayEntryKey, Bool).self) { group in
      group.addTask {
        let admitted = await registry.admit(keyA, reported: reported)
        return (keyA, admitted)
      }
      group.addTask {
        let admitted = await registry.admit(keyB, reported: reported)
        return (keyB, admitted)
      }
      var collected: [(GatewayEntryKey, Bool)] = []
      for await item in group {
        collected.append(item)
      }
      return collected
    }

    let admitted = results.filter(\.1)
    let refused = results.filter { !$0.1 }
    #expect(admitted.count == 1)
    #expect(refused.count == 1)

    // Both approved Mac records remain registered; only the admitted entry is active.
    let snapshots = await registry.currentSnapshots()
    #expect(snapshots.count == 2)
    let activeSnapshots = snapshots.filter { $0.status.isActiveSession }
    #expect(activeSnapshots.count == 1)
    #expect(activeSnapshots.first?.key == admitted.first?.0)
    #expect(activeSnapshots.first?.gatewayID?.rawValue == reported)
  }
}

private func artifactThread(_ id: String, file: String) -> NessaConversationView {
  var turn = NessaTurn(executionId: "\(id)-turn", userText: "", status: "done", error: nil, parts: [])
  turn.files = [NessaFileAttachment(name: file, mimeType: "text/plain")]
  return NessaConversationView(
    conversationId: id, messages: [turn], permissions: [], truncated: false,
    interactionViewError: nil, runtime: nil)
}
private func artifactChat(_ id: String, at updatedAtMs: Double) -> NessaConversation {
  NessaConversation(
    conversationId: id, title: id, preview: nil, updatedAtMs: updatedAtMs, running: false,
    channelId: "ch_aaaaaaaaaa")
}
@MainActor private func settle(_ model: ProjectArtifactsModel) async {
  for _ in 0..<400 {
    model.update(model.currentChats())
    if !model.reads.busy, !model.currentChats().contains(where: \.needsRead) {
      model.update(model.currentChats())
      return
    }
    try? await Task.sleep(for: .milliseconds(5))
  }
}
@MainActor private func artifactTitles(_ model: ProjectArtifactsModel) -> [String] {
  model.sections.flatMap(\.artifacts).map(\.title)
}

@Test @MainActor func savedPreviewsAreReadAgainOnceTheirChatChanges() async {
  let repository = DelayedRepository()
  let model = await previewModel(repository)
  let first = artifactThread("thread", file: "first.txt")
  let second = artifactThread("thread", file: "second.txt")
  model.conversations = [artifactChat("thread", at: 1_000)]
  await repository.useImmediateReads(["thread": first])
  await model.loadPreview("thread")
  #expect(model.previewState(for: "thread") == .available(first))
  #expect(!model.previewNeedsRead("thread"))

  // Unchanged chat: the saved preview stands and nothing is read again.
  await repository.useImmediateReads(["thread": second])
  await model.loadPreview("thread")
  #expect(await repository.totalReadCount == 1)

  // The list reports a newer change: the preview is stale and is read again.
  model.conversations = [artifactChat("thread", at: 2_000)]
  #expect(model.previewNeedsRead("thread"))
  // Until then the old preview still shows, rather than nothing.
  #expect(model.previewState(for: "thread") == .available(first))
  await model.loadPreview("thread")
  #expect(await repository.totalReadCount == 2)
  #expect(model.previewState(for: "thread") == .available(second))
  #expect(!model.previewNeedsRead("thread"))
}

@Test @MainActor func theArtifactsPagePicksUpChatsAndChangesWhileOpen() async {
  let repository = DelayedRepository()
  let store = await previewModel(repository)
  store.conversations = [artifactChat("thread", at: 1_000)]
  await repository.useImmediateReads([
    "thread": artifactThread("thread", file: "first.txt"),
    "later": artifactThread("later", file: "later.txt"),
  ])
  let page = ProjectArtifactsModel(
    store: store,
    channel: NessaChannel(channelId: "ch_aaaaaaaaaa", name: "home", folder: ""))
  await settle(page)
  #expect(artifactTitles(page) == ["first.txt"])

  // A chat made while the page is open is read and listed, newest first.
  store.conversations = [artifactChat("later", at: 3_000), artifactChat("thread", at: 1_000)]
  await settle(page)
  #expect(artifactTitles(page) == ["later.txt", "first.txt"])
  #expect(await repository.totalReadCount == 2)

  // The same chats unchanged: nothing is read again.
  page.update(page.currentChats())
  #expect(await repository.totalReadCount == 2)

  // A chat that changed is read again and its new artifact shows.
  await repository.useImmediateReads([
    "thread": artifactThread("thread", file: "second.txt"),
    "later": artifactThread("later", file: "later.txt"),
  ])
  store.conversations = [artifactChat("thread", at: 4_000), artifactChat("later", at: 3_000)]
  await settle(page)
  #expect(artifactTitles(page) == ["second.txt", "later.txt"])
  #expect(await repository.totalReadCount == 3)
}
