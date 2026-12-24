import Foundation
import Testing

@testable import NessaFeatures

private final class BoxedCredentialStore: NessaCredentialStoring, @unchecked Sendable {
  private var value: String?
  init(_ initial: String? = nil) { self.value = initial }
  func load() -> String? { value }
  func save(_ credential: String) throws { value = credential }
}

private struct ImmediateRecoveryWait: RecoveryWaiting {
  func wait(for duration: Duration) async throws {
    try await Task.sleep(for: .milliseconds(5))
  }
}

/// Wraps `MockRepository` with `ConnectionLeasing`, `LinkedProductConnecting`,
private struct MockCreateRefused: Error {}

/// `AuthenticatedGatewaySessionProviding`, and `NessaTaskGateway` so
/// `GatewaysViewModel` can be exercised end-to-end with deterministic gateway
/// IDs, failure injection, and per-gateway task abilities.
private actor MockGatewayRepository: MessagingRepository, AgentDirectory, ChannelDirectory,
  ConversationFollowing, ReviewNoticeSource, ConnectionLeasing, LinkedProductConnecting,
  AuthenticatedGatewaySessionProviding, NessaTaskGateway
{
  let inner: MockRepository
  let reportedGatewayID: String?
  let taskAbilitiesOffered: NessaTaskAbilities
  private(set) var tasksSnapshot: [NessaTask]
  private var seededConversations: [NessaConversation]?
  private var seededChannels: [NessaChannel]?
  private var seededPermissions: [String: [NessaPermission]]
  private var activeLease: GatewayConnectionLease?
  private var remainingConnectFailures: [Error]
  private var failAuthenticatedSession: Bool
  private var dialGate: CheckedContinuation<Void, Never>?
  private var holdNextDial = false
  private var dialStartedContinuation: CheckedContinuation<Void, Never>?
  private(set) var connectCount = 0
  private(set) var retireCount = 0
  private(set) var disconnectCount = 0
  private(set) var followCount = 0
  private(set) var activeFollowCount = 0
  private(set) var waitingReviewsCount = 0
  private(set) var taskAbilitiesCount = 0
  private(set) var followTasksCount = 0
  private(set) var activeTaskFollowCount = 0
  private var taskFeedContinuations: [UUID: AsyncThrowingStream<NessaTaskUpdate, Error>.Continuation] = [:]
  private(set) var createdTaskDrafts: [NessaTaskDraft] = []
  private(set) var movedTasks: [(taskID: String, move: NessaTaskMove)] = []
  private(set) var priorityUpdates: [(taskID: String, priority: NessaTaskPriority)] = []
  private(set) var commentedTasks: [(taskID: String, body: String)] = []
  private var failTaskCreates = false
  private var failTaskMoves = false
  private var nextCreatedTaskNumber = 100
  private(set) var archivedCalls: [(archived: Bool, conversationID: String)] = []
  private(set) var deletedIDs: [String] = []
  private(set) var answeredCalls: [(conversationID: String, optionID: String)] = []
  private(set) var sentCalls: [(conversationID: String, text: String)] = []
  private var failCreates = false

  init(
    gatewayID: String? = "gw-default",
    inner: MockRepository = MockRepository(),
    connectFailures: [Error] = [],
    failAuthenticatedSession: Bool = false,
    holdNextDial: Bool = false,
    taskAbilities: NessaTaskAbilities = [.follow],
    tasksSnapshot: [NessaTask] = [],
    conversations: [NessaConversation]? = nil,
    channels: [NessaChannel]? = nil,
    permissions: [String: [NessaPermission]] = [:]
  ) {
    self.inner = inner
    self.reportedGatewayID = gatewayID
    self.remainingConnectFailures = connectFailures
    self.failAuthenticatedSession = failAuthenticatedSession
    self.holdNextDial = holdNextDial
    self.taskAbilitiesOffered = taskAbilities
    self.tasksSnapshot = tasksSnapshot
    self.seededConversations = conversations
    self.seededChannels = channels
    self.seededPermissions = permissions
  }

  nonisolated var attachmentPolicy: AttachmentPolicy { inner.attachmentPolicy }

  func enqueueConnectFailure(_ error: Error) {
    remainingConnectFailures.append(error)
  }

  func setFailCreates(_ fail: Bool) {
    failCreates = fail
  }

  func setTasksSnapshot(_ tasks: [NessaTask]) {
    tasksSnapshot = tasks
  }

  func setFailTaskCreates(_ fail: Bool) {
    failTaskCreates = fail
  }

  func setFailTaskMoves(_ fail: Bool) {
    failTaskMoves = fail
  }

  func emitTaskChanges(_ tasks: [NessaTask]) {
    for continuation in taskFeedContinuations.values {
      continuation.yield(.changed(tasks))
    }
  }

  func setHoldNextDial(_ hold: Bool) {
    holdNextDial = hold
  }

  func seed(conversations: [NessaConversation]) {
    seededConversations = conversations
  }

  func seed(channels: [NessaChannel]) {
    seededChannels = channels
  }

  func seed(permissions: [NessaPermission], in conversationID: String) {
    seededPermissions[conversationID] = permissions
  }

  func waitForDialStart() async {
    if dialGate != nil || connectCount > 0 { return }
    await withCheckedContinuation { continuation in
      dialStartedContinuation = continuation
    }
  }

  func releaseDial() {
    let gate = dialGate
    dialGate = nil
    gate?.resume()
  }

  func connect(address: String, credential: String, instance: String) async throws {
    connectCount += 1
    if !remainingConnectFailures.isEmpty {
      throw remainingConnectFailures.removeFirst()
    }
    await inner.connect(address: address, credential: credential, instance: instance)
  }

  func connectWithLease(address: String, credential: String, instance: String) async throws
    -> GatewayConnectionLease
  {
    connectCount += 1
    if !remainingConnectFailures.isEmpty {
      throw remainingConnectFailures.removeFirst()
    }
    await inner.connect(address: address, credential: credential, instance: instance)
    let lease = GatewayConnectionLease()
    activeLease = lease
    return lease
  }

  func connectLinked(_ exchange: any GatewayProductExchange, scope: PhoneCacheScope) async throws
    -> GatewayConnectionLease
  {
    connectCount += 1
    if holdNextDial {
      holdNextDial = false
      let started = dialStartedContinuation
      dialStartedContinuation = nil
      started?.resume()
      await withTaskCancellationHandler {
        await withCheckedContinuation { continuation in
          dialGate = continuation
        }
      } onCancel: {
        Task { await self.releaseDial() }
      }
      try Task.checkCancellation()
    }
    if !remainingConnectFailures.isEmpty {
      throw remainingConnectFailures.removeFirst()
    }
    await inner.connect(address: "linked://\(scope.key)", credential: "", instance: "test")
    let lease = GatewayConnectionLease()
    activeLease = lease
    return lease
  }

  func drainLinked() async throws {}

  func retire(_ lease: GatewayConnectionLease) async {
    retireCount += 1
    if activeLease == lease {
      activeLease = nil
      await inner.disconnect()
    }
  }

  func disconnect() async {
    disconnectCount += 1
    activeLease = nil
    await inner.disconnect()
  }

  func authenticatedSession(for lease: GatewayConnectionLease) async throws
    -> AuthenticatedGatewaySession
  {
    guard activeLease == lease, !failAuthenticatedSession else {
      throw NessaGatewayError.disconnected
    }
    return AuthenticatedGatewaySession(
      connection: lease,
      snapshot: GatewaySessionSnapshot(
        identity: GatewaySessionSnapshot.Identity(
          gatewayID: reportedGatewayID ?? "",
          principalID: "p1",
          organizationID: "org1",
          membershipID: "m1",
          credentialID: "c1",
          audienceID: "aud1"
        ),
        expiresAt: nil,
        grants: [],
        methods: []
      )
    )
  }

  // MARK: - NessaTaskGateway

  func taskAbilities() async -> NessaTaskAbilities {
    taskAbilitiesCount += 1
    guard activeLease != nil else { return [] }
    return taskAbilitiesOffered
  }

  func followTasks(in projectID: String?) async throws -> NessaTaskFeed {
    followTasksCount += 1
    activeTaskFollowCount += 1
    let token = UUID()
    let snapshot = tasksSnapshot
    let (changes, continuation) = AsyncThrowingStream<NessaTaskUpdate, Error>.makeStream()
    taskFeedContinuations[token] = continuation
    continuation.onTermination = { [weak self] _ in
      Task { await self?.taskFeedEnded(token) }
    }
    return NessaTaskFeed(snapshot: snapshot, changes: changes)
  }

  private func taskFeedEnded(_ token: UUID) {
    if taskFeedContinuations.removeValue(forKey: token) != nil {
      activeTaskFollowCount = max(0, activeTaskFollowCount - 1)
    }
  }

  func readTask(_ id: String) async throws -> NessaTaskDetail {
    guard let found = tasksSnapshot.first(where: { $0.id == id }) else {
      throw NessaTaskRefusal(code: "issue_not_found")
    }
    return NessaTaskDetail(task: found, description: "Description for \(found.title)")
  }

  func createTask(_ draft: NessaTaskDraft) async throws -> NessaTask {
    createdTaskDrafts.append(draft)
    if failTaskCreates {
      throw NessaTaskRefusal(code: "issues_unavailable")
    }
    let number = nextCreatedTaskNumber
    nextCreatedTaskNumber += 1
    return NessaTask(
      id: "iss_created_\(number)", number: number, projectID: draft.projectID,
      title: draft.trimmedTitle, status: .todo, priority: draft.priority, labels: draft.labels,
      createdBy: NessaTaskActor(kind: .person, id: "you"), createdAtMs: 500, updatedAtMs: 500,
      version: 1, changeSeq: UInt64(number))
  }

  func moveTask(_ task: NessaTask, by move: NessaTaskMove) async throws -> NessaTask {
    movedTasks.append((task.id, move))
    if failTaskMoves {
      throw NessaTaskRefusal(code: "issue_status_move")
    }
    var updated = task
    switch move {
    case .setStatus(.close): updated.status = .done
    case .setStatus(.cancel): updated.status = .canceled
    case .setStatus(.reopen), .setStatus(.unpark): updated.status = .todo
    case .setStatus(.park): updated.status = .backlog
    case .releaseLead:
      updated.status = .todo
      updated.leadThreadID = nil
    }
    updated.changeSeq += 1
    return updated
  }

  func setPriority(_ priority: NessaTaskPriority, of task: NessaTask) async throws -> NessaTask {
    priorityUpdates.append((task.id, priority))
    var updated = task
    updated.priority = priority
    updated.changeSeq += 1
    return updated
  }

  func comment(_ body: String, on taskID: String) async throws -> NessaTaskCommentReceipt {
    commentedTasks.append((taskID, body))
    return NessaTaskCommentReceipt(entryID: "entry_\(commentedTasks.count)", taskID: taskID, atMs: 999)
  }

  // MARK: - MessagingRepository

  func agents() async throws -> [AgentProfile] { try await inner.agents() }
  func channels() async throws -> [NessaChannel] {
    if let seededChannels { return seededChannels }
    return try await inner.channels()
  }
  func list() async throws -> NessaConversationList {
    if let seededConversations {
      return NessaConversationList(conversations: seededConversations, complete: true)
    }
    return try await inner.list()
  }
  func listArchived() async throws -> NessaConversationList { try await inner.listArchived() }
  func setArchived(_ archived: Bool, conversationID: String) async throws {
    archivedCalls.append((archived, conversationID))
    if seededConversations != nil {
      seededConversations?.removeAll { $0.id == conversationID }
      return
    }
    try await inner.setArchived(archived, conversationID: conversationID)
  }
  func read(_ id: String) async throws -> NessaConversationView {
    if let seededConversations,
      seededConversations.contains(where: { $0.id == id })
    {
      return NessaConversationView(
        conversationId: id,
        messages: [],
        permissions: seededPermissions[id] ?? [],
        truncated: false,
        interactionViewError: nil,
        runtime: NessaRuntime(agent: "nessa", model: nil)
      )
    }
    return try await inner.read(id)
  }
  func create(agent: String?, model: String?) async throws -> String {
    try await inner.create(agent: agent, model: model)
  }
  func create(agent: String?, model: String?, channel: String?) async throws -> String {
    try await inner.create(agent: agent, model: model, channel: channel)
  }
  func create(conversationID: String, agent: String?, model: String?, channel: String?)
    async throws -> String
  {
    if failCreates { throw MockCreateRefused() }
    if seededConversations != nil {
      seededConversations?.insert(
        NessaConversation(
          conversationId: conversationID, title: "New conversation", preview: "",
          updatedAtMs: Date().timeIntervalSince1970 * 1000, running: false, channelId: channel),
        at: 0
      )
      return conversationID
    }
    return try await inner.create(
      conversationID: conversationID, agent: agent, model: model, channel: channel)
  }
  func send(_ text: String, attachments: [DraftAttachment], conversationID: String) async throws
    -> String
  {
    sentCalls.append((conversationID, text))
    if seededConversations != nil {
      return "exec-\(sentCalls.count)"
    }
    return try await inner.send(text, attachments: attachments, conversationID: conversationID)
  }
  func imageData(for attachment: NessaStoredAttachment) async throws -> Data? {
    try await inner.imageData(for: attachment)
  }
  func answer(
    _ permission: NessaPermission, option: NessaPermission.Option, conversationID: String
  ) async throws {
    answeredCalls.append((conversationID, option.id))
    if seededPermissions[conversationID] != nil {
      seededPermissions[conversationID]?.removeAll { $0.id == permission.id }
      return
    }
    try await inner.answer(permission, option: option, conversationID: conversationID)
  }
  func delete(_ conversationID: String) async throws {
    deletedIDs.append(conversationID)
    if seededConversations != nil {
      seededConversations?.removeAll { $0.id == conversationID }
      return
    }
    try await inner.delete(conversationID)
  }

  func follow(_ id: String?, after: ConversationCursor?) async throws
    -> AsyncThrowingStream<ConversationUpdate, Error>
  {
    followCount += 1
    activeFollowCount += 1
    if seededConversations != nil {
      return AsyncThrowingStream { continuation in
        let holdTask = Task {
          try? await Task.sleep(for: .seconds(600))
          continuation.finish()
        }
        continuation.onTermination = { _ in
          holdTask.cancel()
          Task { await self.decrementActiveFollow() }
        }
      }
    }
    let innerStream = try await inner.follow(id, after: after)
    return AsyncThrowingStream { continuation in
      let forwardTask = Task {
        do {
          for try await update in innerStream {
            continuation.yield(update)
          }
          continuation.finish()
        } catch {
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { _ in
        forwardTask.cancel()
        Task { await self.decrementActiveFollow() }
      }
    }
  }

  private func decrementActiveFollow() {
    activeFollowCount = max(0, activeFollowCount - 1)
  }

  func waitingReviews() async -> AsyncStream<WaitingReviews> {
    waitingReviewsCount += 1
    if !seededPermissions.isEmpty {
      let reviews: [WaitingReviews.Review] = seededPermissions.flatMap { conversationID, perms in
        perms.map { perm in
          WaitingReviews.Review(
            conversationId: conversationID,
            executionId: perm.executionId,
            permissionId: perm.permissionId,
            tool: perm.toolName,
            title: perm.title
          )
        }
      }
      return AsyncStream { continuation in
        continuation.yield(WaitingReviews(reviews: reviews))
        continuation.finish()
      }
    }
    return await inner.waitingReviews()
  }
}

private actor StubExchange: GatewayProductExchange {
  func ready() async throws -> Data { Data() }
  func request(method: String, parameters: Data) async throws -> Data { Data() }
  func events() async throws -> [Data] { [] }
  nonisolated func requestClose() {}
  func close() async -> GatewayProductCloseObservation {
    GatewayProductCloseObservation(released: true, failure: nil)
  }
}

private struct StubLinkedProducts: LinkedProductOpening {
  let desktops: [UUID: LinkedDesktop]
  func open(_ desktop: LinkedDesktop, instance: String) async throws -> any GatewayProductExchange {
    StubExchange()
  }
  func storedDesktop(id: UUID) async -> LinkedDesktop? {
    desktops[id]
  }
}

private struct StubHostedProducts: HostedProductOpening {
  func open(_ organization: HostedOrganization, instance: String) async throws
    -> any GatewayProductExchange
  {
    StubExchange()
  }
}

private func makeDesktop(id: UUID = UUID(), name: String, linkedAtMs: UInt64 = 1_000)
  -> LinkedDesktop
{
  LinkedDesktop(
    id: id, name: name, gateway: "nk-\(name.lowercased())", address: "", receiver: "r1",
    linkedAtMs: linkedAtMs, relay: "relay.nessa.dev:443", fingerprint: "F98D",
    nativeKey: "nk-\(name.lowercased())")
}

private func makeTask(id: String, number: Int, title: String) -> NessaTask {
  NessaTask(
    id: id, number: number, projectID: "proj-1", title: title, status: .todo, priority: .medium,
    createdBy: NessaTaskActor(kind: .person, id: "user-1"), createdAtMs: 1_000, updatedAtMs: 1_000,
    changeSeq: 1)
}

/// The current entry, its delivery scope and its connection, as one comparable token.
@MainActor
private func connectionToken(_ gateways: GatewaysViewModel) -> String {
  let key = gateways.currentKey?.description ?? "fallback"
  return "\(key):\(gateways.current.deliveryScopeRevision):\(gateways.current.connectionRevision)"
}

@MainActor
private func waitUntil(
  timeoutMs: Int = 2_000,
  _ condition: @MainActor () -> Bool
) async -> Bool {
  let deadline = ContinuousClock.now + .milliseconds(timeoutMs)
  while ContinuousClock.now < deadline {
    if condition() { return true }
    try? await Task.sleep(for: .milliseconds(10))
  }
  return condition()
}

// MARK: - Multi-live approved Macs & precedence (slice 5)

@Test @MainActor
func twoApprovedMacsBothConnectInForegroundAndSwitchingKeepsBothLive() async {
  let macA = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macB = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let keyA = GatewayEntryKey(macA.id)
  let keyB = GatewayEntryKey(macB.id)

  let sharedPreferences = InMemoryChatPreferences()
  let repoA = MockGatewayRepository(gatewayID: "gw-studio")
  let repoB = MockGatewayRepository(gatewayID: "gw-macbook")

  let registry = GatewayRegistry()
  let gateways = GatewaysViewModel(
    registry: registry,
    linkedProducts: StubLinkedProducts(desktops: [macA.id: macA, macB.id: macB]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let repo: MockGatewayRepository
      if case .accountMac(let d) = source, d.id == macB.id {
        repo = repoB
      } else {
        repo = repoA
      }
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: sharedPreferences,
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macA.id, organization: nil, instance: "phone-1")

  let bothConnected = await waitUntil {
    gateways.store(for: keyA)?.connected == true
      && gateways.store(for: keyB)?.connected == true
      && gateways.snapshot(for: keyA)?.status == .connected
      && gateways.snapshot(for: keyB)?.status == .connected
  }
  #expect(bothConnected)

  let storeA = gateways.store(for: keyA)
  let storeB = gateways.store(for: keyB)
  #expect(storeA != nil)
  #expect(storeB != nil)
  #expect(storeA !== storeB)
  #expect(gateways.current === storeA)
  #expect(gateways.snapshot(for: keyA)?.status == .connected)
  #expect(gateways.snapshot(for: keyB)?.status == .connected)
  #expect(await repoA.connectCount == 1)
  #expect(await repoB.connectCount == 1)

  // Switch current Mac from A to B: BOTH stay live (no teardown of A, no re-dial of B).
  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macB.id, organization: nil, instance: "phone-1",
    asked: true)

  #expect(gateways.current === storeB)
  #expect(storeA?.connected == true)
  #expect(storeB?.connected == true)
  #expect(await repoA.retireCount == 0)
  #expect(await repoB.retireCount == 0)
  #expect(await repoA.connectCount == 1)
  #expect(await repoB.connectCount == 1)

  // Switch back to A: both STILL remain live with zero teardown.
  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macA.id, organization: nil, instance: "phone-1",
    asked: false)

  #expect(gateways.current === storeA)
  #expect(storeA?.connected == true)
  #expect(storeB?.connected == true)
  #expect(await repoA.retireCount == 0)
  #expect(await repoB.retireCount == 0)
  #expect(await repoA.connectCount == 1)
  #expect(await repoB.connectCount == 1)
}

@Test @MainActor
func thirdMacRespectsTwoDialCapThenConnectsWhenSlotFrees() async {
  // Use deterministic UUIDs so launch order among non-current entries is macB before macC.
  let macA = makeDesktop(
    id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, name: "Studio",
    linkedAtMs: 1_000)
  let macB = makeDesktop(
    id: UUID(uuidString: "00000000-0000-4000-8000-000000000002")!, name: "MacBook",
    linkedAtMs: 2_000)
  let macC = makeDesktop(
    id: UUID(uuidString: "00000000-0000-4000-8000-000000000003")!, name: "Mini",
    linkedAtMs: 3_000)
  let keyA = GatewayEntryKey(macA.id)
  let keyB = GatewayEntryKey(macB.id)
  let keyC = GatewayEntryKey(macC.id)

  // Hold dials on A and B so both concurrent dial slots are occupied.
  let sharedPreferences = InMemoryChatPreferences()
  let repoA = MockGatewayRepository(gatewayID: "gw-studio", holdNextDial: true)
  let repoB = MockGatewayRepository(gatewayID: "gw-macbook", holdNextDial: true)
  let repoC = MockGatewayRepository(gatewayID: "gw-mini")

  let gateways = GatewaysViewModel(
    registry: GatewayRegistry(),
    linkedProducts: StubLinkedProducts(desktops: [macA.id: macA, macB.id: macB, macC.id: macC]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let repo: MockGatewayRepository
      if case .accountMac(let d) = source {
        switch d.id {
        case macA.id: repo = repoA
        case macB.id: repo = repoB
        default: repo = repoC
        }
      } else {
        repo = repoA
      }
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: sharedPreferences,
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  let syncTask = Task { @MainActor in
    await gateways.sync(
      desktops: [macA, macB, macC], currentDesktopID: macA.id, organization: nil,
      instance: "phone-1")
  }

  // Wait until both A and B are actively dialing.
  await repoA.waitForDialStart()
  await repoB.waitForDialStart()
  try? await Task.sleep(for: .milliseconds(30))

  // While 2 dials are in-flight, Mac C MUST NOT dial (respects 2-dial cap).
  #expect(await repoA.connectCount == 1)
  #expect(await repoB.connectCount == 1)
  #expect(await repoC.connectCount == 0)

  // Release Mac A: once A connects, a dial slot frees up and Mac C immediately dials and connects!
  await repoA.releaseDial()
  let cConnected = await waitUntil { gateways.store(for: keyC)?.connected == true }
  #expect(cConnected)
  #expect(await repoC.connectCount == 1)

  // Release Mac B so all three are live.
  await repoB.releaseDial()
  await syncTask.value
  let allConnected = await waitUntil {
    gateways.store(for: keyA)?.connected == true
      && gateways.store(for: keyB)?.connected == true
      && gateways.store(for: keyC)?.connected == true
  }
  #expect(allConnected)
}

@Test @MainActor
func nonCurrentLostEntersProbeBackoffThenRemountsOnProbe() async {
  let macA = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macB = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let keyA = GatewayEntryKey(macA.id)
  let keyB = GatewayEntryKey(macB.id)

  let repoA = MockGatewayRepository(gatewayID: "gw-studio")
  let awayError = RetainedSessionError.session(
    RetainedSessionFailure(
      cache: .away, enrollment: nil, kind: .cache, privateState: nil, runtimeDiagnostic: nil))
  let repoB = MockGatewayRepository(gatewayID: "gw-macbook", connectFailures: [awayError])

  actor ProbeGate {
    private var scheduled: [(Duration, CheckedContinuation<Void, Error>)] = []
    private var waitForSchedule: CheckedContinuation<Duration, Never>?

    func sleep(_ duration: Duration) async throws {
      try await withCheckedThrowingContinuation { continuation in
        scheduled.append((duration, continuation))
        if let waiter = waitForSchedule {
          waitForSchedule = nil
          waiter.resume(returning: duration)
        }
      }
    }

    func waitForScheduledDelay() async -> Duration {
      if let first = scheduled.first { return first.0 }
      return await withCheckedContinuation { continuation in
        waitForSchedule = continuation
      }
    }

    func fireNext() {
      guard !scheduled.isEmpty else { return }
      let (_, continuation) = scheduled.removeFirst()
      continuation.resume()
    }
  }

  let sharedPreferences = InMemoryChatPreferences()
  let probeGate = ProbeGate()
  let registry = GatewayRegistry(probeSleep: { duration in
    try await probeGate.sleep(duration)
  })
  let gateways = GatewaysViewModel(
    registry: registry,
    linkedProducts: StubLinkedProducts(desktops: [macA.id: macA, macB.id: macB]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let repo = (source == .accountMac(macB)) ? repoB : repoA
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: sharedPreferences,
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macA.id, organization: nil, instance: "phone-1")

  // Mac B's initial dial fails with .away -> transitions to .asleep and schedules 30s probe backoff.
  let delay = await probeGate.waitForScheduledDelay()
  #expect(delay == .seconds(30))
  #expect(gateways.snapshot(for: keyA)?.status == .connected)
  let asleep = await waitUntil { gateways.snapshot(for: keyB)?.status == .asleep }
  #expect(asleep)
  #expect(await repoB.connectCount == 1)

  // Fire the scheduled probe timer -> .probeDue(token:) -> remounts Mac B and connects!
  await probeGate.fireNext()
  let recovered = await waitUntil {
    gateways.store(for: keyB)?.connected == true
      && gateways.snapshot(for: keyB)?.status == .connected
  }
  #expect(recovered)
  #expect(await repoB.connectCount == 2)
}

@Test @MainActor
func directorySightingWakesAsleepNonCurrentMacAndDialTimeoutDeliversLost() async {
  let macA = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macB = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let keyB = GatewayEntryKey(macB.id)

  let repoA = MockGatewayRepository(gatewayID: "gw-studio")
  // Mac B's first dial hangs forever -> triggers dialTimeout -> .lost -> .unreachable.
  let repoB = MockGatewayRepository(gatewayID: "gw-macbook", holdNextDial: true)

  let sharedPreferences = InMemoryChatPreferences()
  let fixedNowMs: UInt64 = 10_000
  let registry = GatewayRegistry(
    probeSleep: { _ in try await Task.sleep(for: .seconds(600)) },
    nowMs: { fixedNowMs }
  )
  let gateways = GatewaysViewModel(
    registry: registry,
    linkedProducts: StubLinkedProducts(desktops: [macA.id: macA, macB.id: macB]),
    hostedProducts: nil,
    dialTimeout: .milliseconds(40),
    nowMs: { fixedNowMs },
    storeFactory: { source, admit, onRetire in
      let repo = (source == .accountMac(macB)) ? repoB : repoA
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: sharedPreferences,
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macA.id, organization: nil, instance: "phone-1")

  // Dial timeout fires and moves Mac B to .unreachable.
  let timedOut = await waitUntil { gateways.snapshot(for: keyB)?.status == .unreachable }
  #expect(timedOut)
  #expect(await repoB.connectCount == 1)

  // Account directory refresh reports a fresh sighting for Mac B -> wakes and connects!
  let freshCloudMac = CloudMac(
    id: macB.nativeKey ?? macB.gateway,
    name: macB.name,
    platform: "macos",
    relay: macB.relay,
    updatedAtMs: Double(fixedNowMs + 500)
  )
  await gateways.noteDirectoryRefresh([freshCloudMac], nowMs: fixedNowMs + 1_000)

  let woke = await waitUntil {
    gateways.store(for: keyB)?.connected == true
      && gateways.snapshot(for: keyB)?.status == .connected
  }
  #expect(woke)
  #expect(await repoB.connectCount == 2)
}

@Test @MainActor
func backgroundSuspendsAllAndForegroundResumesAllAndDisconnectStopsAutoConnect() async {
  let macA = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macB = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let keyA = GatewayEntryKey(macA.id)
  let keyB = GatewayEntryKey(macB.id)

  let sharedPreferences = InMemoryChatPreferences()
  let repoA = MockGatewayRepository(gatewayID: "gw-studio")
  let repoB = MockGatewayRepository(gatewayID: "gw-macbook")

  let gateways = GatewaysViewModel(
    registry: GatewayRegistry(),
    linkedProducts: StubLinkedProducts(desktops: [macA.id: macA, macB.id: macB]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let repo = (source == .accountMac(macB)) ? repoB : repoA
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: sharedPreferences,
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macA.id, organization: nil, instance: "phone-1")
  let bothLive = await waitUntil {
    gateways.store(for: keyA)?.connected == true && gateways.store(for: keyB)?.connected == true
  }
  #expect(bothLive)

  // Background suspends ALL stores.
  await gateways.setForeground(false)
  #expect(gateways.store(for: keyA)?.connected == false)
  #expect(gateways.store(for: keyB)?.connected == false)

  // Foreground resumes ALL stores (current via resumeConnection, non-current via policy).
  await gateways.setForeground(true)
  let bothResumed = await waitUntil {
    gateways.store(for: keyA)?.connected == true && gateways.store(for: keyB)?.connected == true
  }
  #expect(bothResumed)
  #expect(await repoA.connectCount == 2)
  #expect(await repoB.connectCount == 2)

  // Disconnect turns automatic connection off -> closes non-current too, and neither auto-connects.
  await gateways.current.manualDisconnect()
  let bothDisconnected = await waitUntil {
    gateways.store(for: keyA)?.connected == false && gateways.store(for: keyB)?.connected == false
  }
  #expect(bothDisconnected)

  await gateways.setForeground(false)
  await gateways.setForeground(true)
  try? await Task.sleep(for: .milliseconds(40))
  #expect(gateways.store(for: keyA)?.connected == false)
  #expect(gateways.store(for: keyB)?.connected == false)
  #expect(await repoA.connectCount == 2)
  #expect(await repoB.connectCount == 2)
}

@Test @MainActor
func perEntryWatchesStartAndStopWithEachLiveEntry() async {
  let macA = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macB = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let keyA = GatewayEntryKey(macA.id)
  let keyB = GatewayEntryKey(macB.id)

  let sharedPreferences = InMemoryChatPreferences()
  let repoA = MockGatewayRepository(gatewayID: "gw-studio")
  let repoB = MockGatewayRepository(gatewayID: "gw-macbook")

  let gateways = GatewaysViewModel(
    registry: GatewayRegistry(),
    linkedProducts: StubLinkedProducts(desktops: [macA.id: macA, macB.id: macB]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let repo = (source == .accountMac(macB)) ? repoB : repoA
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: sharedPreferences,
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macA.id, organization: nil, instance: "phone-1")

  let bothWatching = await waitUntil {
    gateways.store(for: keyA)?.connected == true
      && gateways.store(for: keyB)?.connected == true
  }
  #expect(bothWatching)
  // Wait for both watchInbox and watchReviews tasks to start on both entries.
  let deadline = ContinuousClock.now + .seconds(2)
  while ContinuousClock.now < deadline {
    let aFollow = await repoA.followCount
    let bFollow = await repoB.followCount
    let aReviews = await repoA.waitingReviewsCount
    let bReviews = await repoB.waitingReviewsCount
    if aFollow >= 1 && bFollow >= 1 && aReviews >= 1 && bReviews >= 1 {
      break
    }
    try? await Task.sleep(for: .milliseconds(10))
  }
  #expect(await repoA.followCount >= 1)
  #expect(await repoB.followCount >= 1)
  #expect(await repoA.waitingReviewsCount >= 1)
  #expect(await repoB.waitingReviewsCount >= 1)

  // Background closes both entries and cancels their watch tasks.
  await gateways.setForeground(false)
  let cancelDeadline = ContinuousClock.now + .seconds(2)
  while ContinuousClock.now < cancelDeadline {
    let aActive = await repoA.activeFollowCount
    let bActive = await repoB.activeFollowCount
    if aActive == 0 && bActive == 0 {
      break
    }
    try? await Task.sleep(for: .milliseconds(10))
  }
  #expect(await repoA.activeFollowCount == 0)
  #expect(await repoB.activeFollowCount == 0)
}

@Test
func deviceStatusMapsGatewayConnectionStates() {
  #expect(DeviceStatus.label(.connected) == "Connected")
  #expect(DeviceStatus.presence(.connected) == .connected)
  #expect(DeviceStatus.label(.connecting) == "Connecting…")
  #expect(DeviceStatus.presence(.connecting) == .reconnecting)
  #expect(DeviceStatus.label(.reconnecting) == "Reconnecting…")
  #expect(DeviceStatus.presence(.reconnecting) == .reconnecting)
  #expect(DeviceStatus.label(.asleep) == "Asleep")
  #expect(DeviceStatus.presence(.asleep) == .disconnected)
  #expect(DeviceStatus.label(.unreachable) == "Unreachable")
  #expect(DeviceStatus.presence(.unreachable) == .disconnected)
  #expect(DeviceStatus.label(.refused) == "Access refused")
  #expect(DeviceStatus.presence(.refused) == .error)
  #expect(DeviceStatus.label(.identityChanged) == "Identity changed")
  #expect(DeviceStatus.presence(.identityChanged) == .error)
  #expect(DeviceStatus.label(.idle) == "Offline")
  #expect(DeviceStatus.presence(.idle) == .disconnected)
}

@Test @MainActor
func organizationTakesPrecedenceOverMacAndFallsBackOnSignOut() async {
  let mac = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let org = HostedOrganization(origin: "https://acme.nessa.dev")
  let macRepo = MockGatewayRepository(gatewayID: "gw-studio")
  let orgRepo = MockGatewayRepository(gatewayID: "gw-acme")

  let registry = GatewayRegistry()
  let gateways = GatewaysViewModel(
    registry: registry,
    linkedProducts: StubLinkedProducts(desktops: [mac.id: mac]),
    hostedProducts: StubHostedProducts(),
    storeFactory: { source, admit, onRetire in
      let repo: MockGatewayRepository
      if case .organization = source {
        repo = orgRepo
      } else {
        repo = macRepo
      }
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: InMemoryChatPreferences(),
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [mac], currentDesktopID: mac.id, organization: org, instance: "phone-1")

  #expect(gateways.current.connected)
  #expect(gateways.current.connectedGatewayID == "gw-acme")
  #expect(await orgRepo.connectCount == 1)
  #expect(await macRepo.connectCount == 0)

  // Organization signs out: Mac becomes the single live entry.
  await gateways.sync(
    desktops: [mac], currentDesktopID: mac.id, organization: nil, instance: "phone-1")

  #expect(gateways.current.connected)
  #expect(gateways.current.connectedGatewayID == "gw-studio")
  #expect(await orgRepo.retireCount == 1)
  #expect(await macRepo.connectCount == 1)
}

// MARK: - Behaviour-parity suite (slice 4 vs 7957475)

@Test @MainActor
func parity1_watchesAndConnectionTokenAdvanceOnRecoveryAndReconnectLinked() async {
  let mac = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  // First connect fails with a retryable error; second attempt succeeds via ConnectionRecovery.
  let repo = MockGatewayRepository(
    gatewayID: "gw-studio",
    connectFailures: [NessaGatewayError.disconnected]
  )

  let registry = GatewayRegistry()
  let gateways = GatewaysViewModel(
    registry: registry,
    linkedProducts: StubLinkedProducts(desktops: [mac.id: mac]),
    hostedProducts: nil,
    storeFactory: { _, admit, onRetire in
      MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: InMemoryChatPreferences(),
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  let initialToken = connectionToken(gateways)
  await gateways.sync(
    desktops: [mac], currentDesktopID: mac.id, organization: nil, instance: "phone-1")

  // Recovery runs automatically on the store and succeeds without being killed by the registry.
  let recovered = await waitUntil { gateways.current.connected }
  #expect(recovered)
  #expect(await repo.connectCount >= 2)
  let recoveredToken = connectionToken(gateways)
  #expect(recoveredToken != initialToken)

  // Manual disconnect followed by reconnectLinked advances the connection token again.
  await gateways.current.manualDisconnect()
  #expect(!gateways.current.connected)
  let disconnectedToken = connectionToken(gateways)
  #expect(disconnectedToken != recoveredToken)

  await gateways.current.reconnectLinked()
  await gateways.current.settled()
  #expect(gateways.current.connected)
  #expect(connectionToken(gateways) != disconnectedToken)
}

@Test @MainActor
func parity2_linkFailurePreservesRecoveryAndConnectRetriesAfterRevokedAccess() async {
  let mac = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  // First connect fails with a retryable .away RetainedSessionError (the real link failure).
  let awayError = RetainedSessionError.session(
    RetainedSessionFailure(
      cache: .away, enrollment: nil, kind: .cache, privateState: nil, runtimeDiagnostic: nil))
  let repo = MockGatewayRepository(
    gatewayID: "gw-studio",
    connectFailures: [awayError]
  )

  let registry = GatewayRegistry()
  let gateways = GatewaysViewModel(
    registry: registry,
    linkedProducts: StubLinkedProducts(desktops: [mac.id: mac]),
    hostedProducts: nil,
    storeFactory: { _, admit, onRetire in
      MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: InMemoryChatPreferences(),
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [mac], currentDesktopID: mac.id, organization: nil, instance: "phone-1")

  // .away must NOT suspend the store or kill ConnectionRecovery.
  let recovered = await waitUntil { gateways.current.connected }
  #expect(recovered)

  // Now simulate a revoked/denied error on reconnect, then verify explicit Connect retries cleanly.
  await gateways.current.manualDisconnect()
  await repo.enqueueConnectFailure(DesktopLinkFailure.denied)
  await gateways.sync(
    desktops: [mac], currentDesktopID: mac.id, organization: nil, instance: "phone-1", asked: true)
  #expect(!gateways.current.connected)

  // Tapping Connect (asked: true) retries and succeeds.
  await gateways.sync(
    desktops: [mac], currentDesktopID: mac.id, organization: nil, instance: "phone-1", asked: true)
  #expect(gateways.current.connected)
  #expect(!gateways.current.accessRevoked)
}

@Test @MainActor
func parity3_disconnectIsRespectedAcrossBackgroundForegroundAndRelaunchAndConnectWorks() async {
  let mac = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let sharedPreferences = InMemoryChatPreferences()
  let repo = MockGatewayRepository(gatewayID: "gw-studio")

  func makeGateways() -> GatewaysViewModel {
    GatewaysViewModel(
      registry: GatewayRegistry(),
      linkedProducts: StubLinkedProducts(desktops: [mac.id: mac]),
      hostedProducts: nil,
      storeFactory: { _, admit, onRetire in
        MessagesViewModel(
          service: MessagingService(repository: repo, directory: repo),
          credentials: InMemoryCredentialStore(),
          preferences: sharedPreferences,
          recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
          admit: admit,
          onConnectionRetired: onRetire
        )
      }
    )
  }

  let gateways = makeGateways()
  await gateways.sync(
    desktops: [mac], currentDesktopID: mac.id, organization: nil, instance: "phone-1")
  #expect(gateways.current.connected)
  #expect(await repo.connectCount == 1)

  // User taps Disconnect.
  await gateways.current.manualDisconnect()
  #expect(!gateways.current.connected)
  #expect(!gateways.current.automaticConnectionEnabled)

  // Background -> Foreground must stay disconnected (no auto-mount!).
  await gateways.setForeground(false)
  await gateways.setForeground(true)
  try? await Task.sleep(for: .milliseconds(30))
  #expect(!gateways.current.connected)
  #expect(await repo.connectCount == 1)

  // Relaunch with same preferences: non-explicit sync stays disconnected.
  let relaunched = makeGateways()
  await relaunched.sync(
    desktops: [mac], currentDesktopID: mac.id, organization: nil, instance: "phone-1",
    asked: false)
  #expect(!relaunched.current.connected)
  #expect(!relaunched.current.automaticConnectionEnabled)
  #expect(await repo.connectCount == 1)

  // Explicit Connect (asked: true) after Disconnect connects cleanly (no restoreDisconnectedHistory trap).
  await relaunched.sync(
    desktops: [mac], currentDesktopID: mac.id, organization: nil, instance: "phone-1", asked: true)
  #expect(relaunched.current.connected)
  #expect(relaunched.current.automaticConnectionEnabled)
  #expect(await repo.connectCount == 2)
}

@Test @MainActor
func parity4_admissionNeverDeletesMacRecordsOnlyLiveClaimantsCollideAndCurrentKeyStaysValid() async {
  let macA = makeDesktop(name: "Studio A", linkedAtMs: 1_000)
  let macB = makeDesktop(name: "Studio B", linkedAtMs: 2_000)
  let keyA = GatewayEntryKey(macA.id)
  let keyB = GatewayEntryKey(macB.id)

  let repoA = MockGatewayRepository(gatewayID: "gw-duplicate-id")
  let repoB = MockGatewayRepository(gatewayID: "gw-duplicate-id")

  let registry = GatewayRegistry()
  let gateways = GatewaysViewModel(
    registry: registry,
    linkedProducts: StubLinkedProducts(desktops: [macA.id: macA, macB.id: macB]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let isB: Bool
      if case .accountMac(let d) = source, d.id == macB.id {
        isB = true
      } else {
        isB = false
      }
      let repo = isB ? repoB : repoA
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: InMemoryChatPreferences(),
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  // Connect macA first; it is admitted and owns "gw-duplicate-id".
  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macA.id, organization: nil, instance: "phone-1")
  #expect(gateways.store(for: keyA)?.connected == true)
  #expect(gateways.currentKey == keyA)

  // While macA is LIVE, macB tries to handshake the same gatewayID.
  let storeB = await gateways.ensureStore(for: keyB)
  #expect(storeB != nil)
  await storeB?.connectLinked(
    macB, instance: "phone-1", products: StubLinkedProducts(desktops: [macB.id: macB]))

  // macB is refused: its receipt is retired, watchInbox/follow is NEVER called,
  // NEITHER approved Mac record is removed from snapshots, and currentKey stays keyA (not nil!).
  #expect(storeB?.connected == false)
  #expect(storeB?.admissionRefused == true)
  #expect(await repoB.retireCount >= 1)
  #expect(await repoB.followCount == 0)
  #expect(gateways.snapshots.count == 2)
  #expect(gateways.currentKey == keyA)
  #expect(gateways.current === gateways.store(for: keyA))

  // Now switch to macB: macA is suspended/idle (NOT a live claimant anymore), so macB IS admitted!
  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macB.id, organization: nil, instance: "phone-1",
    asked: true)
  #expect(gateways.currentKey == keyB)
  #expect(gateways.store(for: keyA)?.connected == false)
  #expect(gateways.store(for: keyB)?.connected == true)
  #expect(gateways.store(for: keyB)?.admissionRefused == false)
  #expect(gateways.snapshots.count == 2)
}

@Test @MainActor
func parity5_tasksFollowCurrentGatewayClientAndAbilitiesWorkPerGateway() async {
  let macA = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macB = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let taskA = makeTask(id: "t-a", number: 1, title: "Studio task")
  let taskB = makeTask(id: "t-b", number: 2, title: "MacBook task")

  let repoA = MockGatewayRepository(
    gatewayID: "gw-studio", taskAbilities: [.follow, .create], tasksSnapshot: [taskA])
  let repoB = MockGatewayRepository(
    gatewayID: "gw-macbook", taskAbilities: [.follow], tasksSnapshot: [taskB])

  let dependencies = NessaDependencies(
    mode: .live,
    repository: MockRepository(),
    credentials: InMemoryCredentialStore(),
    preferences: InMemoryChatPreferences(),
    recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
    gatewayRepositoryFactory: { source in
      if case .accountMac(let d) = source, d.id == macB.id {
        return repoB
      }
      return repoA
    }
  )

  let gateways = GatewaysViewModel(
    registry: GatewayRegistry(),
    linkedProducts: StubLinkedProducts(desktops: [macA.id: macA, macB.id: macB]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      dependencies.makeGatewayStore(for: source, admit: admit, onRetire: onRetire)
    },
    tasksFactory: { store in
      dependencies.makeTasksViewModel(for: store)
    }
  )

  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macA.id, organization: nil, instance: "phone-1")
  // Task feeds stay open for as long as Tasks is visible, so the test drives visibility and
  // waits for the board instead of awaiting `follow` (which only returns when the feed ends).
  gateways.setTasksVisible(true)
  let studioFollowed = await waitUntil {
    gateways.currentDestination.tasks.board["t-a"]?.title == "Studio task"
  }

  #expect(studioFollowed)
  #expect(gateways.currentDestination.tasks.available)
  #expect(gateways.currentDestination.tasks.abilities == [.follow, .create])
  #expect(await repoA.taskAbilitiesCount >= 1)

  // Switch to Mac B: the current tasks switch to Mac B's client and follows Mac B's tasks.
  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macB.id, organization: nil, instance: "phone-1",
    asked: true)
  let macBookFollowed = await waitUntil {
    gateways.currentDestination.tasks.board["t-b"]?.title == "MacBook task"
  }

  #expect(macBookFollowed)
  #expect(gateways.currentDestination.tasks.available)
  #expect(gateways.currentDestination.tasks.abilities == [.follow])
  #expect(gateways.currentDestination.tasks.board["t-a"] == nil)
  #expect(await repoB.taskAbilitiesCount >= 1)
  gateways.setTasksVisible(false)
}

@Test @MainActor
func parity6_fallbackStoreIsSuspendedWhenMacBecomesCurrentAndAllSuspendedOnBackground() async {
  let mac = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let fallbackRepo = MockGatewayRepository(gatewayID: "gw-fallback")
  let macRepo = MockGatewayRepository(gatewayID: "gw-studio")
  let creds = BoxedCredentialStore("secret-token")

  let gateways = GatewaysViewModel(
    registry: GatewayRegistry(),
    linkedProducts: StubLinkedProducts(desktops: [mac.id: mac]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let repo: MockGatewayRepository
      if case .accountMac = source {
        repo = macRepo
      } else {
        repo = fallbackRepo
      }
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: creds,
        preferences: InMemoryChatPreferences(),
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  // No Macs yet -> fallback store connects to saved address.
  await gateways.sync(
    desktops: [], currentDesktopID: nil, organization: nil, instance: "phone-1",
    savedAddress: "ws://127.0.0.1:7420/session")
  #expect(gateways.currentKey == nil)
  let fallback = gateways.current
  #expect(fallback.connected)
  #expect(await fallbackRepo.connectCount == 1)

  // Mac becomes current -> fallback store MUST be suspended before Mac connects.
  await gateways.sync(
    desktops: [mac], currentDesktopID: mac.id, organization: nil, instance: "phone-1",
    savedAddress: "ws://127.0.0.1:7420/session")
  #expect(gateways.currentKey == GatewayEntryKey(mac.id))
  #expect(!fallback.connected)
  #expect(await fallbackRepo.retireCount == 1)
  #expect(gateways.current.connected)

  // Backgrounding suspends all stores.
  await gateways.setForeground(false)
  #expect(!gateways.current.connected)
  #expect(!fallback.connected)
  #expect(await macRepo.retireCount == 1)
}

@Test @MainActor
func parity7_foregroundResumesWithoutClearingConversationsViewsOrPins() async throws {
  let mac = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let repo = MockGatewayRepository(gatewayID: "gw-studio")

  let gateways = GatewaysViewModel(
    registry: GatewayRegistry(),
    linkedProducts: StubLinkedProducts(desktops: [mac.id: mac]),
    hostedProducts: nil,
    storeFactory: { _, admit, onRetire in
      MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: InMemoryChatPreferences(),
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [mac], currentDesktopID: mac.id, organization: nil, instance: "phone-1")
  #expect(gateways.current.connected)
  let firstChatID = try #require(gateways.current.conversations.first?.id)
  await gateways.current.refresh(firstChatID)
  gateways.current.togglePin(firstChatID)

  #expect(!gateways.current.conversations.isEmpty)
  #expect(gateways.current.views[firstChatID] != nil)
  #expect(gateways.current.isPinned(firstChatID))

  // Background suspends the socket while preserving loaded conversations, views, and pins.
  await gateways.setForeground(false)
  #expect(!gateways.current.connected)
  #expect(await repo.retireCount == 1)

  // Foreground calls resumeConnection() -> re-dials without clearing state!
  await gateways.setForeground(true)
  #expect(!gateways.current.conversations.isEmpty)
  #expect(gateways.current.views[firstChatID] != nil)
  #expect(gateways.current.isPinned(firstChatID))

  let reconnected = await waitUntil { gateways.current.connected }
  #expect(reconnected)
  #expect(await repo.connectCount == 2)
  #expect(gateways.current.views[firstChatID] != nil)
  #expect(gateways.current.isPinned(firstChatID))
}

@Test @MainActor
func failedAuthenticatedSessionDoesNotFabricateGatewayIDOrBindAdmission() async {
  let mac = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let repo = MockGatewayRepository(gatewayID: "gw-studio", failAuthenticatedSession: true)

  let gateways = GatewaysViewModel(
    registry: GatewayRegistry(),
    linkedProducts: StubLinkedProducts(desktops: [mac.id: mac]),
    hostedProducts: nil,
    storeFactory: { _, admit, onRetire in
      MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: InMemoryChatPreferences(),
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [mac], currentDesktopID: mac.id, organization: nil, instance: "phone-1")

  #expect(gateways.current.connected)
  #expect(gateways.current.connectedGatewayID == nil)
  #expect(gateways.snapshots.first?.gatewayID == nil)
}

@Test @MainActor
func reentrantSyncPreservesExplicitSelectionAndSuspendsDroppedSlot() async {
  let macA = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macB = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let keyB = GatewayEntryKey(macB.id)

  let repoA = MockGatewayRepository(gatewayID: "gw-studio")
  let repoB = MockGatewayRepository(gatewayID: "gw-macbook")

  let gateways = GatewaysViewModel(
    registry: GatewayRegistry(),
    linkedProducts: StubLinkedProducts(desktops: [macA.id: macA, macB.id: macB]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let repo: MockGatewayRepository
      if case .accountMac(let d) = source, d.id == macB.id {
        repo = repoB
      } else {
        repo = repoA
      }
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: InMemoryChatPreferences(),
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macA.id, organization: nil, instance: "phone-1")
  await gateways.select(keyB)
  #expect(gateways.currentKey == keyB)
  #expect(gateways.store(for: keyB)?.connected == true)

  // Reentrant sync with the same currentDesktopID (macB.id, set by select) preserves selection.
  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macB.id, organization: nil, instance: "phone-1")
  #expect(gateways.currentKey == keyB)

  // Removing macB suspends its store before dropping its slot.
  let storeB = gateways.store(for: keyB)
  await gateways.sync(
    desktops: [macA], currentDesktopID: macA.id, organization: nil, instance: "phone-1")
  #expect(storeB?.connected == false)
  #expect(gateways.store(for: keyB) == nil)
  #expect(await repoB.retireCount == 1)
}

@Test @MainActor
func aMacMadeCurrentWhileInTheBackgroundConnectsOnForeground() async throws {
  let studio = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let laptop = makeDesktop(name: "Laptop", linkedAtMs: 2_000)
  let studioRepo = MockGatewayRepository(gatewayID: "gw-studio")
  let laptopRepo = MockGatewayRepository(gatewayID: "gw-laptop")
  let gateways = GatewaysViewModel(
    registry: GatewayRegistry(),
    linkedProducts: StubLinkedProducts(desktops: [studio.id: studio, laptop.id: laptop]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let repo: MockGatewayRepository =
        if case .accountMac(let desktop) = source, desktop.id == laptop.id { laptopRepo } else { studioRepo }
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: InMemoryChatPreferences(),
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [studio], currentDesktopID: studio.id, organization: nil, instance: "phone-1")
  #expect(gateways.current.connected)

  await gateways.setForeground(false)
  await gateways.sync(
    desktops: [studio, laptop], currentDesktopID: laptop.id, organization: nil,
    instance: "phone-1", made: .desktop(laptop))
  #expect(await laptopRepo.connectCount == 0)

  await gateways.setForeground(true)
  let connected = await waitUntil { gateways.current.connected }
  #expect(connected)
  #expect(await laptopRepo.connectCount == 1)
}

@Test @MainActor
func connectAfterDisconnectReconnectsCurrentAndNonCurrentMacsWithSharedPreferences() async {
  let macA = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macB = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let keyA = GatewayEntryKey(macA.id)
  let keyB = GatewayEntryKey(macB.id)

  let sharedPreferences = InMemoryChatPreferences()
  let repoA = MockGatewayRepository(gatewayID: "gw-studio")
  let repoB = MockGatewayRepository(gatewayID: "gw-macbook")

  let gateways = GatewaysViewModel(
    registry: GatewayRegistry(),
    linkedProducts: StubLinkedProducts(desktops: [macA.id: macA, macB.id: macB]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let repo = (source == .accountMac(macB)) ? repoB : repoA
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: sharedPreferences,
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macA.id, organization: nil, instance: "phone-1")
  let bothLive = await waitUntil {
    gateways.store(for: keyA)?.connected == true
      && gateways.store(for: keyB)?.connected == true
  }
  #expect(bothLive)
  #expect(await repoA.connectCount == 1)
  #expect(await repoB.connectCount == 1)

  // Disconnect turns automatic connection off and disconnects both Macs.
  await gateways.current.manualDisconnect()
  let bothDisconnected = await waitUntil {
    gateways.store(for: keyA)?.connected == false
      && gateways.store(for: keyB)?.connected == false
  }
  #expect(bothDisconnected)

  // Explicit Connect (asked: true) must reconnect BOTH current Mac A and non-current Mac B.
  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macA.id, organization: nil, instance: "phone-1",
    asked: true)
  let bothReconnected = await waitUntil {
    gateways.store(for: keyA)?.connected == true
      && gateways.store(for: keyB)?.connected == true
      && gateways.snapshot(for: keyA)?.status == .connected
      && gateways.snapshot(for: keyB)?.status == .connected
  }
  #expect(bothReconnected)
  #expect(await repoA.connectCount == 2)
  #expect(await repoB.connectCount == 2)

  // Disconnect again, then switch current to Mac B via Devices (asked: true) -> both reconnect.
  await gateways.current.manualDisconnect()
  let disconnectedAgain = await waitUntil {
    gateways.store(for: keyA)?.connected == false
      && gateways.store(for: keyB)?.connected == false
  }
  #expect(disconnectedAgain)

  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macB.id, organization: nil, instance: "phone-1",
    asked: true)
  let bothReconnectedAfterSwitch = await waitUntil {
    gateways.currentKey == keyB
      && gateways.store(for: keyA)?.connected == true
      && gateways.store(for: keyB)?.connected == true
      && gateways.snapshot(for: keyA)?.status == .connected
      && gateways.snapshot(for: keyB)?.status == .connected
  }
  #expect(bothReconnectedAfterSwitch)
  #expect(await repoA.connectCount == 3)
  #expect(await repoB.connectCount == 3)

  // Disconnect again, then switch current via select(keyA) -> both reconnect.
  await gateways.current.manualDisconnect()
  let disconnectedThird = await waitUntil {
    gateways.store(for: keyA)?.connected == false
      && gateways.store(for: keyB)?.connected == false
  }
  #expect(disconnectedThird)

  await gateways.select(keyA)
  let bothReconnectedAfterSelect = await waitUntil {
    gateways.currentKey == keyA
      && gateways.store(for: keyA)?.connected == true
      && gateways.store(for: keyB)?.connected == true
      && gateways.snapshot(for: keyA)?.status == .connected
      && gateways.snapshot(for: keyB)?.status == .connected
  }
  #expect(bothReconnectedAfterSelect)
  #expect(await repoA.connectCount == 4)
  #expect(await repoB.connectCount == 4)
}

@Test @MainActor
func formerlyCurrentMacThatWentAwayAutoConnectsWhenBecomingCurrentAgain() async {
  let macA = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macB = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let keyA = GatewayEntryKey(macA.id)
  let keyB = GatewayEntryKey(macB.id)

  let sharedPreferences = InMemoryChatPreferences()
  let repoA = MockGatewayRepository(gatewayID: "gw-studio")
  let repoB = MockGatewayRepository(gatewayID: "gw-macbook")

  let registry = GatewayRegistry(
    probeSleep: { _ in try await Task.sleep(for: .seconds(600)) }
  )
  let gateways = GatewaysViewModel(
    registry: registry,
    linkedProducts: StubLinkedProducts(desktops: [macA.id: macA, macB.id: macB]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let repo = (source == .accountMac(macB)) ? repoB : repoA
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: sharedPreferences,
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  // Both A (current) and B (non-current) connect.
  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macA.id, organization: nil, instance: "phone-1")
  let bothLive = await waitUntil {
    gateways.store(for: keyA)?.connected == true && gateways.store(for: keyB)?.connected == true
  }
  #expect(bothLive)
  #expect(await repoA.connectCount == 1)
  #expect(await repoB.connectCount == 1)

  // Switch to B (asked): A is demoted to non-current while remaining live.
  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macB.id, organization: nil, instance: "phone-1",
    asked: true)
  #expect(gateways.currentKey == keyB)
  #expect(gateways.store(for: keyA)?.connected == true)

  // Report .away for A (now non-current) -> closes A and puts it in .asleep.
  let mountA = await registry.machineState(for: keyA)?.mount ?? 1
  await registry.reportOutcome(key: keyA, event: .away(mount: mountA, atMs: 5_000))
  let aClosed = await waitUntil {
    gateways.store(for: keyA)?.connected == false
      && gateways.snapshot(for: keyA)?.status == .asleep
  }
  #expect(aClosed)

  // Forget B -> sync with only [A], current: A, WITHOUT asked -> A MUST auto-connect!
  await gateways.sync(
    desktops: [macA], currentDesktopID: macA.id, organization: nil, instance: "phone-1",
    asked: false)
  let aReconnected = await waitUntil {
    gateways.currentKey == keyA
      && gateways.store(for: keyA)?.connected == true
      && gateways.snapshot(for: keyA)?.status == .connected
  }
  #expect(aReconnected)
  #expect(await repoA.connectCount == 2)
}

@Test @MainActor
func mountNonCurrentEarlyReturnAbortsMountInsteadOfStickingInConnecting() async {
  let macA = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macB = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let keyB = GatewayEntryKey(macB.id)

  let sharedPreferences = InMemoryChatPreferences()
  let repoA = MockGatewayRepository(gatewayID: "gw-studio")
  let repoB = MockGatewayRepository(gatewayID: "gw-macbook")

  let registry = GatewayRegistry()
  let gateways = GatewaysViewModel(
    registry: registry,
    linkedProducts: StubLinkedProducts(desktops: [macA.id: macA, macB.id: macB]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let repo = (source == .accountMac(macB)) ? repoB : repoA
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: sharedPreferences,
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macA.id, organization: nil, instance: "phone-1")
  let bothLive = await waitUntil {
    gateways.store(for: keyB)?.connected == true
  }
  #expect(bothLive)

  // Simulate automatic connection being disabled directly in shared preferences before a
  // non-current reconnect attempt: mountNonCurrent must abort back to .idle (never stuck .connecting).
  sharedPreferences.save(["disabled"], forKey: "nessa.connection.automatic")
  let mountB = await registry.machineState(for: keyB)?.mount ?? 1
  await registry.reportOutcome(key: keyB, event: .away(mount: mountB, atMs: 5_000))
  await gateways.reconnect(keyB)

  #expect(gateways.snapshot(for: keyB)?.status == .idle)
  #expect(await registry.machineState(for: keyB)?.phase == .idle)
  #expect(await repoB.connectCount == 1)
}

@Test @MainActor
func admitDoesNotOverwriteExpectedGatewayIDOnWrongGateway() async {
  let macA = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macB = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let keyB = GatewayEntryKey(macB.id)

  let registry = GatewayRegistry()
  await registry.sync(desktops: [macA, macB], currentDesktopID: macA.id, organization: nil)

  let expectedID = GatewayID(rawValue: "gw-macbook-expected")!
  let wrongID = GatewayID(rawValue: "gw-someone-else")!

  #expect(await registry.admit(keyB, reported: expectedID) == true)
  #expect(await registry.entry(for: keyB)?.gatewayID == expectedID)

  await registry.markInactive(keyB)
  #expect(await registry.admit(keyB, reported: wrongID) == true)
  #expect(await registry.entry(for: keyB)?.gatewayID == expectedID)
  #expect(await registry.machineState(for: keyB)?.gatewayID == expectedID)
}

@Test @MainActor
func staleMarkInactiveDoesNotMarkLiveDemotedMacOffline() async {
  let macA = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macB = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let keyA = GatewayEntryKey(macA.id)

  let registry = GatewayRegistry()
  await registry.sync(desktops: [macA, macB], currentDesktopID: macA.id, organization: nil)
  await registry.markConnected(keyA, gatewayID: GatewayID(rawValue: "gw-studio"))
  await registry.select(GatewayEntryKey(macB.id))

  let activeMount = await registry.demoteToNonCurrent(
    keyA, connected: true, gatewayID: GatewayID(rawValue: "gw-studio"))
  #expect(await registry.entry(for: keyA)?.status == .connected)

  // Stale mount version must be ignored.
  await registry.markInactive(keyA, ifMount: activeMount + 99)
  #expect(await registry.entry(for: keyA)?.status == .connected)
  #expect(await registry.machineState(for: keyA)?.phase == .connected)
}

// MARK: - Merged lists, qualified routes & per-gateway path pruning (slice 6)

private func makeConversation(
  id: String,
  title: String,
  updatedAtMs: Double,
  running: Bool = false,
  channelId: String? = nil,
  preview: String? = nil
) -> NessaConversation {
  NessaConversation(
    conversationId: id,
    title: title,
    preview: preview ?? "Preview for \(title)",
    updatedAtMs: updatedAtMs,
    running: running,
    channelId: channelId
  )
}

private func makePermission(id: String, title: String) -> NessaPermission {
  NessaPermission(
    review: "rev-\(id)",
    executionId: "exec-\(id)",
    permissionId: "perm-\(id)",
    title: title,
    toolName: "shell",
    argumentsJson: "{\"cmd\":\"echo hi\"}",
    options: [
      NessaPermission.Option(id: "allow", label: "Allow", effect: "allow"),
      NessaPermission.Option(id: "deny", label: "Deny", effect: "deny"),
    ]
  )
}

@Test @MainActor
func mergedRecentsAndProjectsKeepCollidingC1DistinctAndSortedByUpdatedAt() async throws {
  let macStudio = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macBook = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let gwStudio = GatewayID(rawValue: "gw-studio")!
  let gwMacBook = GatewayID(rawValue: "gw-macbook")!

  let studioChannel = NessaChannel(channelId: "ch-1", name: "Studio App", folder: "/studio/app")
  let macBookChannel = NessaChannel(channelId: "ch-1", name: "Book API", folder: "/book/api")

  let repoStudio = MockGatewayRepository(
    gatewayID: gwStudio.rawValue,
    conversations: [
      makeConversation(id: "c1", title: "Studio C1", updatedAtMs: 2_000, channelId: "ch-1"),
      makeConversation(id: "c2", title: "Studio C2", updatedAtMs: 3_000),
    ],
    channels: [studioChannel]
  )
  let repoMacBook = MockGatewayRepository(
    gatewayID: gwMacBook.rawValue,
    conversations: [
      makeConversation(id: "c1", title: "MacBook C1", updatedAtMs: 5_000, channelId: "ch-1")
    ],
    channels: [macBookChannel]
  )

  let sharedPreferences = InMemoryChatPreferences()
  let gateways = GatewaysViewModel(
    registry: GatewayRegistry(),
    linkedProducts: StubLinkedProducts(desktops: [macStudio.id: macStudio, macBook.id: macBook]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let repo = (source == .accountMac(macBook)) ? repoMacBook : repoStudio
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: sharedPreferences,
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [macStudio, macBook], currentDesktopID: macStudio.id, organization: nil,
    instance: "phone-1")

  let bothConnected = await waitUntil {
    gateways.store(for: gwStudio)?.connected == true
      && gateways.store(for: gwMacBook)?.connected == true
  }
  #expect(bothConnected)

  // Both Macs' "c1" appear with distinct GatewayItemIDs, sorted newest first across Macs.
  let recents = gateways.recents
  #expect(recents.count == 3)
  #expect(recents.map(\.id) == [
    GatewayItemID(gateway: gwMacBook, raw: "c1"),
    GatewayItemID(gateway: gwStudio, raw: "c2"),
    GatewayItemID(gateway: gwStudio, raw: "c1"),
  ])
  #expect(recents[0].value.title == "MacBook C1")
  #expect(recents[2].value.title == "Studio C1")

  // Memoization returns identical result on repeated reads without recomputing.
  #expect(gateways.recents == recents)

  // Routes resolve to distinct per-gateway stores.
  let studioStore = try #require(gateways.store(for: gwStudio))
  let macBookStore = try #require(gateways.store(for: gwMacBook))
  #expect(studioStore !== macBookStore)
  #expect(studioStore.conversations.first(where: { $0.id == "c1" })?.title == "Studio C1")
  #expect(macBookStore.conversations.first(where: { $0.id == "c1" })?.title == "MacBook C1")

  // Projects are grouped under per-Mac headers in Computers alphabetical order (MacBook, Studio).
  let groups = gateways.projects
  #expect(groups.count == 2)
  #expect(groups[0].headed == true)
  #expect(groups[0].computer?.gatewayID == gwMacBook)
  #expect(groups[0].channels.map(\.id) == [GatewayItemID(gateway: gwMacBook, raw: "ch-1")])
  #expect(groups[1].headed == true)
  #expect(groups[1].computer?.gatewayID == gwStudio)
  #expect(groups[1].channels.map(\.id) == [GatewayItemID(gateway: gwStudio, raw: "ch-1")])
}

@Test @MainActor
func perRowActionsAndOpenChatSendHitOnlyOwningStoreForCollidingC1() async throws {
  let macStudio = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macBook = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let gwStudio = GatewayID(rawValue: "gw-studio")!
  let gwMacBook = GatewayID(rawValue: "gw-macbook")!
  let studioC1 = GatewayItemID(gateway: gwStudio, raw: "c1")
  let macBookC1 = GatewayItemID(gateway: gwMacBook, raw: "c1")

  let permStudio = makePermission(id: "studio", title: "Run build on Studio?")
  let permMacBook = makePermission(id: "macbook", title: "Run test on MacBook?")

  let repoStudio = MockGatewayRepository(
    gatewayID: gwStudio.rawValue,
    conversations: [makeConversation(id: "c1", title: "Studio C1", updatedAtMs: 2_000)],
    permissions: ["c1": [permStudio]]
  )
  let repoMacBook = MockGatewayRepository(
    gatewayID: gwMacBook.rawValue,
    conversations: [makeConversation(id: "c1", title: "MacBook C1", updatedAtMs: 5_000)],
    permissions: ["c1": [permMacBook]]
  )

  let sharedPreferences = InMemoryChatPreferences()
  let gateways = GatewaysViewModel(
    registry: GatewayRegistry(),
    linkedProducts: StubLinkedProducts(desktops: [macStudio.id: macStudio, macBook.id: macBook]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let repo = (source == .accountMac(macBook)) ? repoMacBook : repoStudio
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: sharedPreferences,
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [macStudio, macBook], currentDesktopID: macStudio.id, organization: nil,
    instance: "phone-1")
  let bothReady = await waitUntil {
    gateways.store(for: gwStudio)?.connected == true
      && gateways.store(for: gwMacBook)?.connected == true
  }
  #expect(bothReady)

  let studioStore = try #require(gateways.store(for: gwStudio))
  let macBookStore = try #require(gateways.store(for: gwMacBook))

  // Pin MacBook's c1 -> only MacBook pins c1.
  gateways.togglePin(macBookC1)
  #expect(macBookStore.isPinned("c1"))
  #expect(!studioStore.isPinned("c1"))

  // Mute Studio's c1 -> only Studio mutes c1.
  gateways.toggleAlerts(studioC1)
  #expect(studioStore.mutedChats.contains("c1"))
  #expect(!macBookStore.mutedChats.contains("c1"))

  // Mark MacBook's c1 unread -> only MacBook marks c1 unread.
  gateways.markUnread(macBookC1)
  #expect(macBookStore.unreadChats.contains("c1"))
  #expect(!studioStore.unreadChats.contains("c1"))

  // Sending from an open chat on MacBook goes where the chat's route resolves (the same
  // `destination(for:)` the navigation stack uses): MacBook's store, not Studio (which is
  // current), filed under MacBook's stable entry.
  let outgoing = OutgoingMessagesViewModel()
  let macBookOwner = try #require(gateways.destination(for: macBookC1.gateway))
  #expect(macBookOwner.entry == GatewayEntryKey(macBook.id))
  #expect(macBookOwner.store === macBookStore)
  outgoing.send(
    "Hello MacBook", attachments: [], reply: nil, to: macBookC1.raw,
    entry: macBookOwner.entry, store: macBookOwner.store)
  let sent = await waitUntil { outgoing.messages.isEmpty }
  #expect(sent)
  #expect(await repoMacBook.sentCalls.map(\.text) == ["Hello MacBook"])
  #expect(await repoStudio.sentCalls.isEmpty)

  // Answer permission on MacBook's c1 -> hits repoMacBook only.
  await gateways.answer(permMacBook, option: permMacBook.options[0], in: macBookC1)
  #expect(await repoMacBook.answeredCalls.count == 1)
  #expect(await repoMacBook.answeredCalls.first?.conversationID == "c1")
  #expect(await repoStudio.answeredCalls.isEmpty)

  // Archive Studio's c1 -> hits repoStudio only.
  await gateways.setArchived(true, conversationID: studioC1)
  #expect(await repoStudio.archivedCalls.count == 1)
  #expect(await repoStudio.archivedCalls.first?.conversationID == "c1")
  #expect(await repoMacBook.archivedCalls.isEmpty)

  // Delete MacBook's c1 -> hits repoMacBook only.
  await gateways.deleteConversation(macBookC1)
  #expect(await repoMacBook.deletedIDs == ["c1"])
  #expect(await repoStudio.deletedIDs.isEmpty)
}

@Test @MainActor
func labelsAndProjectGroupsOnlyAppearWithTwoOrMoreComputers() async {
  let macStudio = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macBook = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let gwStudio = GatewayID(rawValue: "gw-studio")!
  let gwMacBook = GatewayID(rawValue: "gw-macbook")!

  let repoStudio = MockGatewayRepository(
    gatewayID: gwStudio.rawValue,
    conversations: [makeConversation(id: "c1", title: "Studio chat", updatedAtMs: 2_000)],
    channels: [NessaChannel(channelId: "ch-a", name: "App", folder: "/app")],
    permissions: ["c1": [makePermission(id: "s1", title: "Approve Studio?")]]
  )
  let repoMacBook = MockGatewayRepository(
    gatewayID: gwMacBook.rawValue,
    conversations: [makeConversation(id: "c1", title: "MacBook chat", updatedAtMs: 3_000)],
    channels: [NessaChannel(channelId: "ch-b", name: "CLI", folder: "/cli")],
    permissions: ["c1": [makePermission(id: "m1", title: "Approve MacBook?")]]
  )

  let sharedPreferences = InMemoryChatPreferences()
  let gateways = GatewaysViewModel(
    registry: GatewayRegistry(),
    linkedProducts: StubLinkedProducts(desktops: [macStudio.id: macStudio, macBook.id: macBook]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let repo = (source == .accountMac(macBook)) ? repoMacBook : repoStudio
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: sharedPreferences,
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  // 1 computer: no Mac labels, unheaded project group.
  await gateways.sync(
    desktops: [macStudio], currentDesktopID: macStudio.id, organization: nil, instance: "phone-1")
  let studioReady = await waitUntil {
    gateways.store(for: gwStudio)?.connected == true
      && gateways.decisions.count == 1
  }
  #expect(studioReady)
  #expect(gateways.computers.count == 1)
  #expect(gateways.showsComputerLabels == false)
  #expect(gateways.projects.count == 1)
  #expect(gateways.projects[0].headed == false)
  #expect(gateways.decisions.allSatisfy { $0.computerLabel == nil })

  // 2 computers: Mac labels appear and projects split into headed per-Mac groups.
  await gateways.sync(
    desktops: [macStudio, macBook], currentDesktopID: macStudio.id, organization: nil,
    instance: "phone-1")
  let bothReady = await waitUntil {
    gateways.computers.count == 2 && gateways.decisions.count == 2
  }
  #expect(bothReady)
  #expect(gateways.showsComputerLabels == true)
  #expect(gateways.projects.count == 2)
  #expect(gateways.projects.allSatisfy { $0.headed })
  #expect(gateways.projects.map { $0.computer?.label } == ["MacBook", "Studio"])
  #expect(Set(gateways.decisions.compactMap(\.computerLabel)) == ["MacBook", "Studio"])
}

@Test @MainActor
func mergedDecisionsAndAgentsGlanceSumAcrossLiveMacs() async {
  let macStudio = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macBook = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let gwStudio = GatewayID(rawValue: "gw-studio")!
  let gwMacBook = GatewayID(rawValue: "gw-macbook")!

  let repoStudio = MockGatewayRepository(
    gatewayID: gwStudio.rawValue,
    conversations: [
      makeConversation(id: "c1", title: "Studio decision", updatedAtMs: 4_000),
      makeConversation(id: "c2", title: "Studio worker", updatedAtMs: 3_000, running: true),
      makeConversation(id: "c3", title: "Studio unread", updatedAtMs: 2_000),
    ],
    permissions: ["c1": [makePermission(id: "s1", title: "Studio review")]]
  )
  let repoMacBook = MockGatewayRepository(
    gatewayID: gwMacBook.rawValue,
    conversations: [
      makeConversation(id: "c1", title: "MacBook decision", updatedAtMs: 6_000),
      makeConversation(id: "c4", title: "MacBook worker 1", updatedAtMs: 5_000, running: true),
      makeConversation(id: "c5", title: "MacBook worker 2", updatedAtMs: 1_500, running: true),
      makeConversation(id: "c6", title: "MacBook earlier", updatedAtMs: 1_000),
    ],
    permissions: ["c1": [makePermission(id: "m1", title: "MacBook review")]]
  )

  let sharedPreferences = InMemoryChatPreferences()
  let gateways = GatewaysViewModel(
    registry: GatewayRegistry(),
    linkedProducts: StubLinkedProducts(desktops: [macStudio.id: macStudio, macBook.id: macBook]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let repo = (source == .accountMac(macBook)) ? repoMacBook : repoStudio
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: sharedPreferences,
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [macStudio, macBook], currentDesktopID: macStudio.id, organization: nil,
    instance: "phone-1")
  let bothReady = await waitUntil {
    gateways.agentsGlance.count(.needsYou) == 2 && gateways.agentsGlance.count(.working) == 3
  }
  #expect(bothReady)

  gateways.markUnread(GatewayItemID(gateway: gwStudio, raw: "c3"))

  let glance = gateways.agentsGlance
  #expect(glance.count(.needsYou) == 2)
  #expect(glance.ids(.needsYou) == [
    GatewayItemID(gateway: gwMacBook, raw: "c1"),
    GatewayItemID(gateway: gwStudio, raw: "c1"),
  ])
  #expect(glance.count(.working) == 3)
  #expect(glance.count(.finished) == 1)
  #expect(glance.ids(.finished) == [GatewayItemID(gateway: gwStudio, raw: "c3")])
  #expect(glance.count(.earlier) == 1)
  #expect(glance.ids(.earlier) == [GatewayItemID(gateway: gwMacBook, raw: "c6")])

  let decisions = gateways.decisions
  #expect(decisions.count == 2)
  #expect(decisions.map(\.id) == [
    GatewayItemID(gateway: gwMacBook, raw: "c1"),
    GatewayItemID(gateway: gwStudio, raw: "c1"),
  ])
  #expect(decisions[0].computerLabel == "MacBook")
  #expect(decisions[1].computerLabel == "Studio")
}

@Test @MainActor
func pathPruningOnForgetAndScopeChangeRemovesOnlyAffectedMacRoutesAndMissingGatewayResolvesNil()
  async
{
  let macStudio = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macBook = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let gwStudio = GatewayID(rawValue: "gw-studio")!
  let gwMacBook = GatewayID(rawValue: "gw-macbook")!

  let repoStudio = MockGatewayRepository(gatewayID: gwStudio.rawValue)
  let repoMacBook = MockGatewayRepository(gatewayID: gwMacBook.rawValue)

  let sharedPreferences = InMemoryChatPreferences()
  let gateways = GatewaysViewModel(
    registry: GatewayRegistry(),
    linkedProducts: StubLinkedProducts(desktops: [macStudio.id: macStudio, macBook.id: macBook]),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let repo = (source == .accountMac(macBook)) ? repoMacBook : repoStudio
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: sharedPreferences,
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [macStudio, macBook], currentDesktopID: macStudio.id, organization: nil,
    instance: "phone-1")
  let bothReady = await waitUntil {
    gateways.store(for: gwStudio)?.connected == true
      && gateways.store(for: gwMacBook)?.connected == true
  }
  #expect(bothReady)

  let studioC1 = GatewayItemID(gateway: gwStudio, raw: "c1")
  let macBookC1 = GatewayItemID(gateway: gwMacBook, raw: "c1")
  let macBookProject = GatewayItem(
    gateway: gwMacBook,
    value: NessaChannel(channelId: "ch-1", name: "API", folder: "/api")
  )
  let initialPath: [NessaRoute] = [
    .agents,
    .chat(id: studioC1, focusComposer: false),
    .channel(macBookProject),
    .chat(id: macBookC1, focusComposer: false),
    .decision(id: studioC1, project: nil),
    .settings,
  ]

  // 1. Forget Studio: only Studio's routes are pruned; MacBook and cross-Mac routes stay.
  let scopesBeforeForget = gateways.gatewayScopeRevisions
  await gateways.sync(
    desktops: [macBook], currentDesktopID: macBook.id, organization: nil, instance: "phone-1")
  let scopesAfterForget = gateways.gatewayScopeRevisions
  let affectedByForget = GatewaysViewModel.affectedGateways(
    from: scopesBeforeForget, to: scopesAfterForget)
  #expect(affectedByForget.contains(gwStudio))
  #expect(!affectedByForget.contains(gwMacBook))

  let prunedAfterForget = NessaRoute.pruning(initialPath, removing: affectedByForget)
  #expect(prunedAfterForget == [
    .agents,
    .channel(macBookProject),
    .chat(id: macBookC1, focusComposer: false),
    .settings,
  ])

  // A route to the disappeared gateway resolves to nil (rendering DisconnectedGatewayView).
  #expect(gateways.store(for: gwStudio) == nil)
  #expect(gateways.store(for: gwMacBook) != nil)
  #expect(DisconnectedGatewayView.title == "This Mac isn't connected")

  // 2. Delivery scope change on one gateway prunes only that gateway's routes.
  let affectedByScopeChange = GatewaysViewModel.affectedGateways(
    from: [gwStudio: 1, gwMacBook: 1],
    to: [gwStudio: 1, gwMacBook: 2]
  )
  #expect(affectedByScopeChange == [gwMacBook])
  let prunedByScope = NessaRoute.pruning(initialPath, removing: affectedByScopeChange)
  #expect(prunedByScope == [
    .agents,
    .chat(id: studioC1, focusComposer: false),
    .decision(id: studioC1, project: nil),
    .settings,
  ])
}

// MARK: - Slice 6 review fixes

@MainActor
private func makeMacGateways(
  _ macs: [(desktop: LinkedDesktop, repo: MockGatewayRepository)],
  registry: GatewayRegistry = GatewayRegistry()
) -> GatewaysViewModel {
  let sharedPreferences = InMemoryChatPreferences()
  var desktops: [UUID: LinkedDesktop] = [:]
  for mac in macs { desktops[mac.desktop.id] = mac.desktop }
  return GatewaysViewModel(
    registry: registry,
    linkedProducts: StubLinkedProducts(desktops: desktops),
    hostedProducts: nil,
    storeFactory: { source, admit, onRetire in
      let repo =
        macs.first { source == .accountMac($0.desktop) }?.repo ?? macs[0].repo
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: sharedPreferences,
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )
}

@MainActor
private func makeIdleStore(_ repo: MockGatewayRepository) -> MessagesViewModel {
  MessagesViewModel(
    service: MessagingService(repository: repo, directory: repo),
    credentials: InMemoryCredentialStore(),
    preferences: InMemoryChatPreferences(),
    recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()))
}

@Test @MainActor
func outgoingMessagesForSharedC1AreScopedToTheirOwnMac() async {
  // Neither store is connected, so each chat can't be made and its message stays, failed.
  let storeA = makeIdleStore(MockGatewayRepository(gatewayID: "gw-a"))
  let storeB = makeIdleStore(MockGatewayRepository(gatewayID: "gw-b"))
  let entryA = GatewayEntryKey()
  let entryB = GatewayEntryKey()
  let outgoing = OutgoingMessagesViewModel()

  // Each chat opens on screen as it starts, as the navigation stack opens it.
  _ = outgoing.start(
    HomeFirstMessage(text: "to A", attachments: []), channel: nil, conversationID: "c1",
    entry: entryA, store: storeA)
  outgoing.onScreen("c1", entry: entryA, true)
  // In flight on A only.
  #expect(outgoing.isSending(in: "c1", entry: entryA))
  #expect(!outgoing.isSending(in: "c1", entry: entryB))
  #expect(!outgoing.isUnmade("c1", entry: entryB))

  _ = outgoing.start(
    HomeFirstMessage(text: "to B", attachments: []), channel: nil, conversationID: "c1",
    entry: entryB, store: storeB)
  outgoing.onScreen("c1", entry: entryB, true)
  let bothFailed = await waitUntil {
    outgoing.messages.count == 2
      && outgoing.messages.allSatisfy { if case .failed = $0.state { true } else { false } }
  }
  #expect(bothFailed)

  #expect(outgoing.messages(in: "c1", entry: entryA, shown: []).map(\.text) == ["to A"])
  #expect(outgoing.messages(in: "c1", entry: entryB, shown: []).map(\.text) == ["to B"])
  #expect(outgoing.isUnmade("c1", entry: entryA))
  #expect(outgoing.isUnmade("c1", entry: entryB))

  // Leaving A's chat hands back only A's message, to A's composer.
  outgoing.onScreen("c1", entry: entryA, false)
  #expect(!outgoing.isUnmade("c1", entry: entryA))
  #expect(outgoing.isUnmade("c1", entry: entryB))
  #expect(outgoing.takeReturned(channel: nil, entry: entryB) == nil)
  #expect(outgoing.takeReturned(channel: nil, entry: entryA)?.text == "to A")
  #expect(outgoing.messages(in: "c1", entry: entryB, shown: []).map(\.text) == ["to B"])
}

@Test @MainActor
func homeMessageSentWhileMacConnectsIsFoundUnderItsReportedIDAfterHandshake() async throws {
  let mac = makeDesktop(name: "MacBook", linkedAtMs: 1_000)
  let key = GatewayEntryKey(mac.id)
  let gwMac = GatewayID(rawValue: "gw-macbook")!
  let repo = MockGatewayRepository(gatewayID: gwMac.rawValue, holdNextDial: true)
  let gateways = makeMacGateways([(mac, repo)])

  let syncing = Task {
    await gateways.sync(
      desktops: [mac], currentDesktopID: mac.id, organization: nil, instance: "phone-1")
  }
  await repo.waitForDialStart()
  let connecting = await waitUntil { gateways.currentKey == key }
  #expect(connecting)

  // Still connecting: the Mac has no reported id yet, so Home files under its stand-in.
  let before = gateways.currentDestination
  #expect(before.gateway == GatewaysViewModel.entryGatewayID(for: key))
  #expect(before.entry == key)
  let outgoing = OutgoingMessagesViewModel()
  let chat = outgoing.start(
    HomeFirstMessage(text: "while connecting", attachments: []), channel: nil,
    entry: before.entry, store: before.store)
  outgoing.onScreen(chat, entry: before.entry, true)
  let failed = await waitUntil {
    if case .failed = outgoing.messages.first?.state { true } else { false }
  }
  #expect(failed)

  await repo.releaseDial()
  await syncing.value
  let connected = await waitUntil {
    gateways.current.connected && gateways.currentGatewayID == gwMac
  }
  #expect(connected)

  // Reopened from Recents under the reported id: still the same Mac's failed bubble.
  let after = try #require(gateways.destination(for: gwMac))
  #expect(after.entry == key)
  #expect(outgoing.isUnmade(chat, entry: after.entry))
  #expect(
    outgoing.messages(in: chat, entry: after.entry, shown: []).map(\.text) == ["while connecting"])

  // Leaving it hands the message back to Home, which now asks under the reported id.
  outgoing.onScreen(chat, entry: after.entry, false)
  #expect(
    outgoing.takeReturned(channel: nil, entry: gateways.currentDestination.entry)?.text
      == "while connecting")
}

@Test @MainActor
func homeNewChatGoesToCurrentMacEvenWhenAnotherMacIsNewestInRecents() async throws {
  let macStudio = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macBook = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let gwStudio = GatewayID(rawValue: "gw-studio")!
  let gwMacBook = GatewayID(rawValue: "gw-macbook")!
  let repoStudio = MockGatewayRepository(
    gatewayID: gwStudio.rawValue,
    conversations: [makeConversation(id: "s1", title: "Studio", updatedAtMs: 1_000)])
  let repoMacBook = MockGatewayRepository(
    gatewayID: gwMacBook.rawValue,
    conversations: [makeConversation(id: "m1", title: "MacBook", updatedAtMs: 9_000)])
  let gateways = makeMacGateways([(macStudio, repoStudio), (macBook, repoMacBook)])

  await gateways.sync(
    desktops: [macStudio, macBook], currentDesktopID: macStudio.id, organization: nil,
    instance: "phone-1")
  let ready = await waitUntil {
    gateways.store(for: gwStudio)?.canCreateChat == true
      && gateways.store(for: gwMacBook)?.connected == true && gateways.recents.count == 2
  }
  #expect(ready)
  #expect(gateways.recents.first?.gateway == gwMacBook)

  let home = gateways.currentDestination
  #expect(home.gateway == gwStudio)
  #expect(home.entry == GatewayEntryKey(macStudio.id))
  #expect(home.store === gateways.store(for: gwStudio))

  // The chat Home starts is Studio's: filed under Studio's entry, never MacBook's.
  let outgoing = OutgoingMessagesViewModel()
  let chat = outgoing.start(
    HomeFirstMessage(text: "new on Studio", attachments: []), channel: nil,
    entry: home.entry, store: home.store)
  outgoing.onScreen(chat, entry: home.entry, true)
  #expect(
    outgoing.messages(in: chat, entry: home.entry, shown: []).map(\.text) == ["new on Studio"])
  #expect(outgoing.messages(in: chat, entry: GatewayEntryKey(macBook.id), shown: []).isEmpty)
  let settled = await waitUntil {
    outgoing.messages.allSatisfy { $0.state != .sending }
  }
  #expect(settled)
  #expect(await repoMacBook.sentCalls.isEmpty)
  #expect(gateways.store(for: gwMacBook)?.pendingCreations.isEmpty == true)
}

@Test @MainActor
func standInGatewayIDsNeverEqualAnIDAGatewayReports() throws {
  let key = GatewayEntryKey()
  let reportedFallback = GatewayID(rawValue: "fallback")!
  let reportedEntry = GatewayID(rawValue: "entry:\(key.description)")!
  #expect(GatewaysViewModel.fallbackGatewayID != reportedFallback)
  #expect(GatewaysViewModel.entryGatewayID(for: key) != reportedEntry)
  #expect(Set([GatewaysViewModel.fallbackGatewayID, reportedFallback]).count == 2)

  let standInItem = GatewayItemID(gateway: GatewaysViewModel.fallbackGatewayID, raw: "c1")
  let reportedItem = GatewayItemID(gateway: reportedFallback, raw: "c1")
  #expect(standInItem != reportedItem)
  #expect(standInItem.token != reportedItem.token)
  #expect(GatewayItemID(token: standInItem.token) == nil)
  #expect(GatewayItemID(token: reportedItem.token) == reportedItem)
  #expect(throws: EncodingError.self) {
    try JSONEncoder().encode(GatewaysViewModel.fallbackGatewayID)
  }
}

@Test @MainActor
func macReportingFallbackAsItsIDStillResolvesToItsOwnStore() async throws {
  let mac = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let reported = GatewayID(rawValue: "fallback")!
  let repo = MockGatewayRepository(gatewayID: reported.rawValue)
  let gateways = makeMacGateways([(mac, repo)])
  await gateways.sync(
    desktops: [mac], currentDesktopID: mac.id, organization: nil, instance: "phone-1")
  let connected = await waitUntil {
    gateways.current.connected && gateways.currentGatewayID == reported
  }
  #expect(connected)
  #expect(gateways.store(for: reported) === gateways.current)
  #expect(gateways.store(for: GatewaysViewModel.fallbackGatewayID) == nil)
}

@Test @MainActor
func slotsClaimingOneGatewayResolveToTheSamePreferredSlotEverywhere() async throws {
  let shared = GatewayID(rawValue: "gw-same")!
  // Dictionary order varies with keys: many fresh pairs make a first-match lookup disagree.
  for _ in 0..<12 {
    let gateways = makeMacGateways([
      (makeDesktop(name: "Unused"), MockGatewayRepository(gatewayID: "gw-unused"))
    ])
    let preferredRepo = MockGatewayRepository(gatewayID: shared.rawValue)
    let preferredStore = makeIdleStore(preferredRepo)
    await preferredStore.connect(address: "mock://preferred", credential: "c", instance: "i")
    #expect(preferredStore.connected)
    #expect(preferredStore.deliveryScopeRevision > 0)
    let otherStore = makeIdleStore(MockGatewayRepository(gatewayID: shared.rawValue))
    #expect(otherStore.deliveryScopeRevision == 0)

    let preferredDesktop = makeDesktop(name: "Preferred")
    let otherDesktop = makeDesktop(name: "Other")
    let preferredKey = GatewayEntryKey(preferredDesktop.id)
    let otherKey = GatewayEntryKey(otherDesktop.id)
    let preferredTasks = TasksViewModel(service: nil)
    gateways.slots[preferredKey] = GatewaysViewModel.Slot(
      snapshot: GatewaySnapshot(
        key: preferredKey, gatewayID: shared, label: "Preferred", kind: .mac,
        status: .connected),
      source: .accountMac(preferredDesktop), store: preferredStore, tasks: preferredTasks)
    gateways.slots[otherKey] = GatewaysViewModel.Slot(
      snapshot: GatewaySnapshot(
        key: otherKey, gatewayID: shared, label: "Other", kind: .mac, status: .idle),
      source: .accountMac(otherDesktop), store: otherStore,
      tasks: TasksViewModel(service: nil))

    #expect(gateways.store(for: shared) === preferredStore)
    #expect(gateways.tasks(for: shared) === preferredTasks)
    #expect(gateways.destination(for: shared)?.entry == preferredKey)
    #expect(gateways.activeEntries.first { $0.gatewayID == shared }?.store === preferredStore)
    #expect(gateways.gatewayScopeRevisions[shared] == preferredStore.deliveryScopeRevision)
    #expect(gateways.label(for: shared) == "Preferred")
  }
}

@Test @MainActor
func realScopeBumpOnOneMacPrunesOnlyItsRoutesAndArchivedAndTasksKeepTheirMac() async throws {
  let macStudio = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macBook = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let gwStudio = GatewayID(rawValue: "gw-studio")!
  let gwMacBook = GatewayID(rawValue: "gw-macbook")!
  let repoStudio = MockGatewayRepository(gatewayID: gwStudio.rawValue)
  let repoMacBook = MockGatewayRepository(gatewayID: gwMacBook.rawValue)
  let gateways = makeMacGateways([(macStudio, repoStudio), (macBook, repoMacBook)])

  await gateways.sync(
    desktops: [macStudio, macBook], currentDesktopID: macStudio.id, organization: nil,
    instance: "phone-1")
  let bothReady = await waitUntil {
    gateways.store(for: gwStudio)?.connected == true
      && gateways.store(for: gwMacBook)?.connected == true
  }
  #expect(bothReady)
  let studioStore = try #require(gateways.store(for: gwStudio))
  let macBookStore = try #require(gateways.store(for: gwMacBook))
  let currentBefore = gateways.currentKey

  let macBookProject = GatewayItem(
    gateway: gwMacBook, value: NessaChannel(channelId: "ch-1", name: "API", folder: "/api"))
  let path: [NessaRoute] = [
    .settings,
    .archived(gwStudio),
    .tasks(project: nil),
    .tasks(project: GatewayItemID(gateway: gwStudio, raw: "ch-studio")),
    .chat(id: GatewayItemID(gateway: gwStudio, raw: "c1"), focusComposer: false),
    .channel(macBookProject),
    .tasks(project: GatewayItemID(gateway: gwMacBook, raw: "ch-1")),
    .archived(gwMacBook),
    .chat(id: GatewayItemID(gateway: gwMacBook, raw: "c1"), focusComposer: false),
  ]

  // A real delivery-scope change on MacBook only (another account on the same Mac).
  let scopesBefore = gateways.gatewayScopeRevisions
  let revisionBefore = macBookStore.deliveryScopeRevision
  await macBookStore.connect(address: "mock://macbook", credential: "other", instance: "phone-1")
  #expect(macBookStore.deliveryScopeRevision > revisionBefore)
  #expect(gateways.currentKey == currentBefore)
  let affected = GatewaysViewModel.affectedGateways(
    from: scopesBefore, to: gateways.gatewayScopeRevisions)
  #expect(affected.contains(gwMacBook))
  #expect(!affected.contains(gwStudio))
  #expect(
    NessaRoute.pruning(path, removing: affected) == [
      .settings,
      .archived(gwStudio),
      .tasks(project: nil),
      .tasks(project: GatewayItemID(gateway: gwStudio, raw: "ch-studio")),
      .chat(id: GatewayItemID(gateway: gwStudio, raw: "c1"), focusComposer: false),
    ])

  // Switching the current Mac never turns Studio's Archived or project Tasks into MacBook's: they
  // name Studio, and resolve to Studio's store (or are pruned with it).
  let scopesBeforeSwitch = gateways.gatewayScopeRevisions
  await gateways.sync(
    desktops: [macStudio, macBook], currentDesktopID: macBook.id, organization: nil,
    instance: "phone-1")
  let switched = await waitUntil {
    gateways.currentKey == GatewayEntryKey(macBook.id) && gateways.current === macBookStore
  }
  #expect(switched)
  let afterSwitch = NessaRoute.pruning(
    [.archived(gwStudio), .tasks(project: GatewayItemID(gateway: gwStudio, raw: "ch-studio"))],
    removing: GatewaysViewModel.affectedGateways(
      from: scopesBeforeSwitch, to: gateways.gatewayScopeRevisions))
  for route in afterSwitch {
    #expect(route.gatewayID == gwStudio)
    #expect(gateways.destination(for: gwStudio)?.store === studioStore)
    #expect(gateways.destination(for: gwStudio)?.store !== gateways.current)
  }
}

@Test @MainActor
func archiveAndDeleteAreUnavailableOnceTheOwningNonCurrentMacDrops() async throws {
  let macStudio = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macBook = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let gwStudio = GatewayID(rawValue: "gw-studio")!
  let gwMacBook = GatewayID(rawValue: "gw-macbook")!
  let repoStudio = MockGatewayRepository(gatewayID: gwStudio.rawValue)
  let repoMacBook = MockGatewayRepository(
    gatewayID: gwMacBook.rawValue,
    conversations: [makeConversation(id: "c1", title: "MacBook", updatedAtMs: 1_000)])
  let registry = GatewayRegistry()
  let gateways = makeMacGateways(
    [(macStudio, repoStudio), (macBook, repoMacBook)], registry: registry)

  await gateways.sync(
    desktops: [macStudio, macBook], currentDesktopID: macStudio.id, organization: nil,
    instance: "phone-1")
  let macBookC1 = GatewayItemID(gateway: gwMacBook, raw: "c1")
  let ready = await waitUntil {
    gateways.store(for: gwStudio)?.connected == true && gateways.canArchive(macBookC1)
  }
  #expect(ready)

  #expect(gateways.canDelete(macBookC1))

  // MacBook (not current) goes away; Studio stays connected and current.
  await gateways.sync(
    desktops: [macStudio], currentDesktopID: macStudio.id, organization: nil,
    instance: "phone-1")
  #expect(gateways.store(for: gwMacBook) == nil)
  #expect(gateways.current.connected)
  #expect(!gateways.canArchive(macBookC1))
  #expect(!gateways.canDelete(macBookC1))
}

@Test @MainActor
func mergedListsRefreshWhenOneMacGainsAConversationChannelOrPermission() async throws {
  let macStudio = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macBook = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let keyMacBook = GatewayEntryKey(macBook.id)
  let gwStudio = GatewayID(rawValue: "gw-studio")!
  let gwMacBook = GatewayID(rawValue: "gw-macbook")!
  let repoStudio = MockGatewayRepository(
    gatewayID: gwStudio.rawValue,
    conversations: [makeConversation(id: "c1", title: "Studio", updatedAtMs: 1_000)],
    channels: [NessaChannel(channelId: "ch-s", name: "Studio App", folder: "/s")])
  let macBookConversation = makeConversation(id: "c1", title: "MacBook", updatedAtMs: 2_000)
  let repoMacBook = MockGatewayRepository(
    gatewayID: gwMacBook.rawValue,
    conversations: [macBookConversation],
    channels: [NessaChannel(channelId: "ch-m", name: "Book API", folder: "/m")])
  let registry = GatewayRegistry()
  let gateways = makeMacGateways(
    [(macStudio, repoStudio), (macBook, repoMacBook)], registry: registry)

  await gateways.sync(
    desktops: [macStudio, macBook], currentDesktopID: macStudio.id, organization: nil,
    instance: "phone-1")
  let ready = await waitUntil {
    gateways.recents.count == 2 && gateways.projects.flatMap(\.channels).count == 2
  }
  #expect(ready)
  #expect(gateways.decisions.isEmpty)
  let macBookStore = try #require(gateways.store(for: gwMacBook))

  // A new conversation, waiting on a decision, arrives on MacBook alone.
  let permission = makePermission(id: "new", title: "Approve on MacBook?")
  await repoMacBook.seed(conversations: [
    makeConversation(id: "c9", title: "MacBook new", updatedAtMs: 3_000), macBookConversation,
  ])
  await repoMacBook.seed(permissions: [permission], in: "c9")
  try await macBookStore.refreshList()
  await macBookStore.refresh("c9")
  let refreshed = await waitUntil {
    gateways.recents.first?.id == GatewayItemID(gateway: gwMacBook, raw: "c9")
      && gateways.decisions.map(\.id) == [GatewayItemID(gateway: gwMacBook, raw: "c9")]
  }
  #expect(refreshed)
  #expect(gateways.recents.count == 3)
  #expect(gateways.decisions.first?.permission == permission)

  // A new project arrives on MacBook (projects are read when it connects).
  await repoMacBook.seed(channels: [
    NessaChannel(channelId: "ch-m", name: "Book API", folder: "/m"),
    NessaChannel(channelId: "ch-n", name: "Book CLI", folder: "/n"),
  ])
  let mount = await registry.machineState(for: keyMacBook)?.mount ?? 1
  await registry.reportOutcome(key: keyMacBook, event: .away(mount: mount, atMs: 5_000))
  await gateways.reconnect(keyMacBook)
  let projectArrived = await waitUntil {
    gateways.projects.flatMap(\.channels).map(\.id).contains(
      GatewayItemID(gateway: gwMacBook, raw: "ch-n"))
  }
  #expect(projectArrived)
}

// MARK: - Slice 7: Computer filter & Mac chooser

@MainActor
private func makeMacGatewaysWithPreferences(
  _ macs: [(desktop: LinkedDesktop, repo: MockGatewayRepository)],
  preferences: InMemoryChatPreferences,
  registry: GatewayRegistry = GatewayRegistry()
) -> GatewaysViewModel {
  var desktops: [UUID: LinkedDesktop] = [:]
  for mac in macs { desktops[mac.desktop.id] = mac.desktop }
  return GatewaysViewModel(
    registry: registry,
    linkedProducts: StubLinkedProducts(desktops: desktops),
    hostedProducts: nil,
    preferences: preferences,
    storeFactory: { source, admit, onRetire in
      let repo =
        macs.first { source == .accountMac($0.desktop) }?.repo ?? macs[0].repo
      return MessagesViewModel(
        service: MessagingService(repository: repo, directory: repo),
        credentials: InMemoryCredentialStore(),
        preferences: preferences,
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )
}

@Test @MainActor
func filterAndLastUsedPersistRejectStandInsAndFallbackWithFewerThanTwoComputers() async {
  let macStudio = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macBook = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let gwStudio = GatewayID(rawValue: "gw-studio")!
  let gwMacBook = GatewayID(rawValue: "gw-macbook")!
  let standIn = GatewayID.standIn("entry:fake")

  let prefs = InMemoryChatPreferences()
  let repoStudio = MockGatewayRepository(gatewayID: gwStudio.rawValue, conversations: [])
  let repoMacBook = MockGatewayRepository(gatewayID: gwMacBook.rawValue, conversations: [])

  let gateways = makeMacGatewaysWithPreferences(
    [(macStudio, repoStudio), (macBook, repoMacBook)],
    preferences: prefs
  )

  // 0 computers: switcher hidden, shownFilter is .all.
  #expect(gateways.showsComputerSwitcher == false)
  #expect(gateways.shownFilter == .all)

  // 1 computer: switcher/chip still hidden even if filter was set.
  await gateways.sync(
    desktops: [macStudio], currentDesktopID: macStudio.id, organization: nil, instance: "phone-1")
  let oneConnected = await waitUntil { gateways.computers.count == 1 }
  #expect(oneConnected)
  #expect(gateways.showsComputerSwitcher == false)

  gateways.setFilter(.one(gwStudio))
  #expect(gateways.filter == .one(gwStudio))
  #expect(prefs.strings(forKey: GatewaysViewModel.filterPreferenceKey) == [gwStudio.rawValue])
  #expect(gateways.shownFilter == .all)

  // Stand-in IDs are rejected by both setFilter and setLastUsedComputer.
  gateways.setFilter(.one(standIn))
  #expect(gateways.filter == .one(gwStudio))
  #expect(prefs.strings(forKey: GatewaysViewModel.filterPreferenceKey) == [gwStudio.rawValue])

  gateways.setLastUsedComputer(gwMacBook)
  #expect(gateways.lastUsedComputer == gwMacBook)
  #expect(prefs.strings(forKey: GatewaysViewModel.lastUsedPreferenceKey) == [gwMacBook.rawValue])

  gateways.setLastUsedComputer(standIn)
  #expect(gateways.lastUsedComputer == gwMacBook)
  #expect(prefs.strings(forKey: GatewaysViewModel.lastUsedPreferenceKey) == [gwMacBook.rawValue])

  // 2 computers: switcher visible and persisted filter becomes active.
  await gateways.sync(
    desktops: [macStudio, macBook], currentDesktopID: macStudio.id, organization: nil,
    instance: "phone-1")
  let twoConnected = await waitUntil { gateways.computers.count == 2 }
  #expect(twoConnected)
  #expect(gateways.showsComputerSwitcher == true)
  #expect(gateways.shownFilter == .one(gwStudio))

  // Reloading a fresh GatewaysViewModel with the same preferences restores filter and lastUsed.
  let reloaded = makeMacGatewaysWithPreferences(
    [(macStudio, MockGatewayRepository(gatewayID: gwStudio.rawValue)),
     (macBook, MockGatewayRepository(gatewayID: gwMacBook.rawValue))],
    preferences: prefs
  )
  #expect(reloaded.filter == .one(gwStudio))
  #expect(reloaded.lastUsedComputer == gwMacBook)

  // Removing the filtered computer falls back to .all.
  await gateways.sync(
    desktops: [macBook], currentDesktopID: macBook.id, organization: nil, instance: "phone-1")
  let studioGone = await waitUntil { gateways.computers.map(\.gatewayID) == [gwMacBook] }
  #expect(studioGone)
  #expect(gateways.showsComputerSwitcher == false)
  #expect(gateways.shownFilter == .all)
}

@Test @MainActor
func computerFilterFiltersRecentsProjectsDecisionsAndAgentsGlance() async {
  let macStudio = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macBook = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let gwStudio = GatewayID(rawValue: "gw-studio")!
  let gwMacBook = GatewayID(rawValue: "gw-macbook")!

  let repoStudio = MockGatewayRepository(
    gatewayID: gwStudio.rawValue,
    conversations: [
      makeConversation(id: "c1", title: "Studio decision", updatedAtMs: 4_000),
      makeConversation(id: "c2", title: "Studio worker", updatedAtMs: 3_000, running: true),
    ],
    channels: [NessaChannel(channelId: "ch-s", name: "Studio App", folder: "/s")],
    permissions: ["c1": [makePermission(id: "p-s", title: "Studio review")]]
  )
  let repoMacBook = MockGatewayRepository(
    gatewayID: gwMacBook.rawValue,
    conversations: [
      makeConversation(id: "c1", title: "MacBook decision", updatedAtMs: 6_000),
      makeConversation(id: "c4", title: "MacBook worker", updatedAtMs: 5_000, running: true),
    ],
    channels: [NessaChannel(channelId: "ch-m", name: "MacBook Web", folder: "/m")],
    permissions: ["c1": [makePermission(id: "p-m", title: "MacBook review")]]
  )

  let prefs = InMemoryChatPreferences()
  let gateways = makeMacGatewaysWithPreferences(
    [(macStudio, repoStudio), (macBook, repoMacBook)],
    preferences: prefs
  )

  await gateways.sync(
    desktops: [macStudio, macBook], currentDesktopID: macStudio.id, organization: nil,
    instance: "phone-1")
  let bothReady = await waitUntil {
    gateways.computers.count == 2
      && gateways.recents.count == 4
      && gateways.decisions.count == 2
      && gateways.projects.flatMap(\.channels).count == 2
  }
  #expect(bothReady)
  #expect(gateways.showsComputerLabels == true)
  #expect(gateways.projects.count == 2)
  #expect(gateways.projects.allSatisfy { $0.headed })

  // Filter to MacBook: Recents, Projects, Decisions, and Agents all show only MacBook.
  gateways.setFilter(.one(gwMacBook))
  #expect(gateways.shownFilter == .one(gwMacBook))
  #expect(gateways.showsComputerSwitcher == true)
  #expect(gateways.showsComputerLabels == false)

  #expect(gateways.recents.map(\.gateway) == [gwMacBook, gwMacBook])
  #expect(gateways.projects.count == 1)
  #expect(gateways.projects[0].headed == false)
  #expect(gateways.projects[0].channels.map(\.gateway) == [gwMacBook])
  #expect(gateways.decisions.map(\.id) == [GatewayItemID(gateway: gwMacBook, raw: "c1")])
  #expect(gateways.decisions[0].computerLabel == nil)
  #expect(gateways.agentsGlance.count(.needsYou) == 1)
  #expect(gateways.agentsGlance.count(.working) == 1)
  #expect(gateways.agentsGlance.ids(.working) == [GatewayItemID(gateway: gwMacBook, raw: "c4")])

  // Switching back to .all restores both Macs and headed project groups.
  gateways.setFilter(.all)
  #expect(gateways.recents.count == 4)
  #expect(gateways.decisions.count == 2)
  #expect(gateways.projects.count == 2)
  #expect(gateways.projects.allSatisfy { $0.headed })
}

/// Two connected Macs (Studio current, MacBook not), filter `.all`, no last-used: Home must ask.
@MainActor
private func makeTwoConnectedMacs() async -> (
  gateways: GatewaysViewModel, prefs: InMemoryChatPreferences,
  studio: (id: GatewayID, repo: MockGatewayRepository),
  macBook: (id: GatewayID, repo: MockGatewayRepository)
) {
  let macStudio = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macBook = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let gwStudio = GatewayID(rawValue: "gw-studio")!
  let gwMacBook = GatewayID(rawValue: "gw-macbook")!
  let repoStudio = MockGatewayRepository(gatewayID: gwStudio.rawValue, conversations: [])
  let repoMacBook = MockGatewayRepository(gatewayID: gwMacBook.rawValue, conversations: [])
  let prefs = InMemoryChatPreferences()
  let gateways = makeMacGatewaysWithPreferences(
    [(macStudio, repoStudio), (macBook, repoMacBook)], preferences: prefs)
  await gateways.sync(
    desktops: [macStudio, macBook], currentDesktopID: macStudio.id, organization: nil,
    instance: "phone-1")
  let bothConnected = await waitUntil {
    gateways.computers.count == 2
      && gateways.computers.allSatisfy { $0.status == .connected }
      && gateways.store(for: gwStudio)?.canCreateChat == true
      && gateways.store(for: gwMacBook)?.canCreateChat == true
  }
  #expect(bothConnected)
  #expect(gateways.defaultNewChatGatewayID == nil)
  return (gateways, prefs, (gwStudio, repoStudio), (gwMacBook, repoMacBook))
}

@Test @MainActor
func homeSendWithNoDefaultAsksKeepsDraftAndDeliversToTheChosenMac() async {
  let setup = await makeTwoConnectedMacs()
  let gateways = setup.gateways
  let outgoing = OutgoingMessagesViewModel()
  let composer = HomeComposerModel(gateways: gateways, outgoing: outgoing)

  composer.draft = "Hello MacBook"
  #expect(composer.canStart)
  // No clear computer: Send asks, and the draft stays in the composer until one is chosen.
  #expect(composer.send() == nil)
  let first = HomeFirstMessage(text: "Hello MacBook", attachments: [])
  #expect(composer.pending == .send(first))
  #expect(composer.draft == "Hello MacBook")
  #expect(outgoing.messages.isEmpty)
  #expect(gateways.lastUsedComputer == nil)

  // The dialog may clear `pending` before running the chosen button: the request it presented
  // still completes on the chosen Mac.
  let request = composer.pending!
  composer.cancel()
  guard case .chat(let chatID) = composer.choose(setup.macBook.id, for: request) else {
    Issue.record("Choosing a live Mac should open the chat")
    return
  }
  #expect(chatID.gateway == setup.macBook.id)
  #expect(composer.draft.isEmpty)
  #expect(composer.picked == setup.macBook.id)
  #expect(composer.selectedTarget == setup.macBook.id)

  let delivered = await waitUntil { outgoing.messages.isEmpty }
  #expect(delivered)
  let macBookSent = await setup.macBook.repo.sentCalls.map(\.text)
  let studioSent = await setup.studio.repo.sentCalls.map(\.text)
  #expect(macBookSent == ["Hello MacBook"])
  #expect(studioSent.isEmpty)
  // Remembered only once the chat was made.
  #expect(gateways.lastUsedComputer == setup.macBook.id)
  #expect(
    setup.prefs.strings(forKey: GatewaysViewModel.lastUsedPreferenceKey)
      == [setup.macBook.id.rawValue])

  // Filtering to Studio overrides last-used.
  gateways.setFilter(.one(setup.studio.id))
  #expect(gateways.defaultNewChatGatewayID == setup.studio.id)
}

@Test @MainActor
func homeCancelKeepsTheDraftAndStartsNothing() async {
  let setup = await makeTwoConnectedMacs()
  let outgoing = OutgoingMessagesViewModel()
  let composer = HomeComposerModel(gateways: setup.gateways, outgoing: outgoing)
  composer.draft = "Keep me"

  #expect(composer.send() == nil)
  composer.cancel()
  #expect(composer.pending == nil)
  #expect(composer.draft == "Keep me")
  #expect(outgoing.messages.isEmpty)
  #expect(setup.gateways.lastUsedComputer == nil)

  // Compose asks the same way and cancelling it starts nothing either.
  #expect(composer.compose() == nil)
  #expect(composer.pending == .compose)
  composer.cancel()
  #expect(composer.pending == nil)
  #expect(setup.gateways.lastUsedComputer == nil)
}

@Test @MainActor
func anUnresolvedChosenComputerNeverRoutesToAnotherMac() async {
  let setup = await makeTwoConnectedMacs()
  let gateways = setup.gateways
  let ghost = GatewayID(rawValue: "gw-ghost")!

  guard case .unavailable(let missing) = gateways.resolveNewChat(on: ghost) else {
    Issue.record("A chosen computer with no live slot must not resolve to another Mac")
    return
  }
  #expect(missing == ghost)
  #expect(gateways.canStartNewChat(gateways.resolveNewChat(on: ghost)) == false)
  #expect(gateways.lastUsedComputer == nil)

  // A chosen live computer resolves to its own store, not the current Mac's.
  guard case .ready(let macBook) = gateways.resolveNewChat(on: setup.macBook.id) else {
    Issue.record("A live chosen computer should resolve")
    return
  }
  #expect(macBook.store === gateways.store(for: setup.macBook.id))
  #expect(macBook.store !== gateways.currentDestination.store)
}

@Test @MainActor
func sidebarNewChatWithNoClearComputerDoesNotPickOne() async {
  let setup = await makeTwoConnectedMacs()
  let gateways = setup.gateways
  let composer = HomeComposerModel(gateways: gateways, outgoing: OutgoingMessagesViewModel())

  // No clear computer: New chat goes to Home and asks there, without picking one.
  #expect(composer.sidebarNewChat() == nil)
  #expect(composer.pending == .compose)
  #expect(composer.picked == nil)
  composer.cancel()
  #expect(gateways.lastUsedComputer == nil)
  #expect(composer.canStart)

  // Once a computer is clear (the filter names it), New chat goes there.
  gateways.setFilter(.one(setup.macBook.id))
  #expect(composer.sidebarNewChat()?.store === gateways.store(for: setup.macBook.id))
}

@Test @MainActor
func lastUsedComputerIsWrittenOnlyAfterAChatIsMade() async {
  let setup = await makeTwoConnectedMacs()
  let gateways = setup.gateways
  let outgoing = OutgoingMessagesViewModel()
  let composer = HomeComposerModel(gateways: gateways, outgoing: outgoing)
  await setup.macBook.repo.setFailCreates(true)

  // Picking in the chip alone remembers nothing.
  composer.picked = setup.macBook.id
  #expect(gateways.lastUsedComputer == nil)

  // A first message whose chat can't be made leaves last-used alone.
  composer.draft = "Never made"
  guard case .chat = composer.send() else {
    Issue.record("Send should start on the picked Mac")
    return
  }
  let failed = await waitUntil { outgoing.messages.isEmpty || outgoing.returned.count == 1 }
  #expect(failed)
  #expect(gateways.lastUsedComputer == nil)
  #expect(setup.prefs.strings(forKey: GatewaysViewModel.lastUsedPreferenceKey) == nil)

  // An empty chat that can't be made leaves it alone too; one that is made records it.
  guard case .ready(let macBook) = gateways.resolveNewChat(on: setup.macBook.id),
    case .ready(let studio) = gateways.resolveNewChat(on: setup.studio.id)
  else {
    Issue.record("Both Macs should resolve")
    return
  }
  #expect(await composer.create(at: macBook) == nil)
  #expect(gateways.lastUsedComputer == nil)
  let made = await composer.create(at: studio)
  #expect(made?.gateway == setup.studio.id)
  #expect(gateways.lastUsedComputer == setup.studio.id)
}

@Test @MainActor
func homeRestoresAFirstMessageBouncedByAnotherComputerAndPointsTheChooserAtIt() async {
  let setup = await makeTwoConnectedMacs()
  let gateways = setup.gateways
  let outgoing = OutgoingMessagesViewModel()
  let composer = HomeComposerModel(gateways: gateways, outgoing: outgoing)
  await setup.macBook.repo.setFailCreates(true)

  composer.picked = setup.macBook.id
  composer.draft = "Bounced"
  guard case .chat = composer.send() else {
    Issue.record("Send should start on the picked Mac")
    return
  }
  let bounced = await waitUntil { outgoing.returned.count == 1 }
  #expect(bounced)

  // The chip moved to Studio meanwhile; MacBook's bounced message still comes back.
  composer.picked = setup.studio.id
  composer.restoreReturned()
  #expect(composer.draft == "Bounced")
  #expect(composer.picked == setup.macBook.id)
  #expect(outgoing.returned.isEmpty)
}

@Test @MainActor
func homeRestoresTheCurrentMacsBouncedMessageWithItsComputerWhileNoneIsChosen() async {
  let setup = await makeTwoConnectedMacs()
  let gateways = setup.gateways
  let outgoing = OutgoingMessagesViewModel()
  let composer = HomeComposerModel(gateways: gateways, outgoing: outgoing)
  await setup.studio.repo.setFailCreates(true)

  composer.picked = setup.studio.id
  composer.draft = "From Studio"
  guard case .chat = composer.send() else {
    Issue.record("Send should start on the picked Mac")
    return
  }
  let bounced = await waitUntil { outgoing.returned.count == 1 }
  #expect(bounced)

  // The chooser no longer names a computer (Home has nothing resolved): the message still comes
  // back pointed at Studio, its own computer, never left to whatever the chip resolves to next.
  composer.picked = nil
  #expect(composer.destination == nil)
  composer.restoreReturned()
  #expect(composer.draft == "From Studio")
  #expect(composer.picked == setup.studio.id)
  #expect(composer.destination?.store === gateways.store(for: setup.studio.id))
}

@Test @MainActor
func setFilterRejectsStandInsForLiveSlotsAndTheFallback() async {
  let setup = await makeTwoConnectedMacs()
  let gateways = setup.gateways
  gateways.setFilter(.one(setup.macBook.id))
  let entryStandIns = gateways.slots.keys.map { GatewaysViewModel.entryGatewayID(for: $0) }
  #expect(!entryStandIns.isEmpty)
  for standIn in entryStandIns + [GatewaysViewModel.fallbackGatewayID] {
    gateways.setFilter(.one(standIn))
    #expect(gateways.filter == .one(setup.macBook.id))
    #expect(
      setup.prefs.strings(forKey: GatewaysViewModel.filterPreferenceKey)
        == [setup.macBook.id.rawValue])
    gateways.setLastUsedComputer(standIn)
    #expect(gateways.lastUsedComputer == nil)
  }
}

// MARK: - Slice 8: Tasks across gateways

private func makeMockTask(
  id: String,
  number: Int,
  status: NessaTaskStatus = .todo,
  priority: NessaTaskPriority = .none,
  projectID: String = NessaChannel.defaultID,
  title: String? = nil,
  leadThreadID: String? = nil,
  updatedAtMs: Double = 100,
  changeSeq: UInt64 = 1
) -> NessaTask {
  NessaTask(
    id: id,
    number: number,
    projectID: projectID,
    title: title ?? "Task \(number)",
    status: status,
    priority: priority,
    leadThreadID: leadThreadID,
    createdBy: NessaTaskActor(kind: .person, id: "owner"),
    createdAtMs: 0,
    updatedAtMs: updatedAtMs,
    version: 1,
    changeSeq: changeSeq
  )
}

@MainActor
private func makeTwoConnectedMacsWithTasks(
  studioTasks: [NessaTask],
  macBookTasks: [NessaTask],
  studioAbilities: NessaTaskAbilities = .all,
  macBookAbilities: NessaTaskAbilities = .all
) async throws -> (
  gateways: GatewaysViewModel,
  prefs: InMemoryChatPreferences,
  studio: (desktop: LinkedDesktop, id: GatewayID, repo: MockGatewayRepository),
  macBook: (desktop: LinkedDesktop, id: GatewayID, repo: MockGatewayRepository)
) {
  let macStudio = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macBook = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let gwStudio = try #require(GatewayID(rawValue: "gw-studio"))
  let gwMacBook = try #require(GatewayID(rawValue: "gw-macbook"))
  let repoStudio = MockGatewayRepository(
    gatewayID: gwStudio.rawValue,
    taskAbilities: studioAbilities,
    tasksSnapshot: studioTasks
  )
  let repoMacBook = MockGatewayRepository(
    gatewayID: gwMacBook.rawValue,
    taskAbilities: macBookAbilities,
    tasksSnapshot: macBookTasks
  )
  let prefs = InMemoryChatPreferences()
  let gateways = makeMacGatewaysWithPreferences(
    [(macStudio, repoStudio), (macBook, repoMacBook)],
    preferences: prefs
  )

  await gateways.sync(
    desktops: [macStudio, macBook],
    currentDesktopID: macStudio.id,
    organization: nil,
    instance: "phone-1"
  )
  let bothReady = await waitUntil {
    gateways.store(for: gwStudio)?.connected == true
      && gateways.store(for: gwMacBook)?.connected == true
      && gateways.computers.count == 2
  }
  #expect(bothReady)
  return (gateways, prefs, (macStudio, gwStudio, repoStudio), (macBook, gwMacBook, repoMacBook))
}

@Test @MainActor
func tasksFollowOnlyWhileVisibleAndForEveryLiveComputer() async throws {
  let setup = try await makeTwoConnectedMacsWithTasks(
    studioTasks: [makeMockTask(id: "iss_1", number: 1, title: "Studio task")],
    macBookTasks: [makeMockTask(id: "iss_1", number: 1, title: "MacBook task")]
  )
  let gateways = setup.gateways
  let studio = setup.studio.repo
  let macBook = setup.macBook.repo

  // Before Tasks is ever opened, each computer is read once (abilities plus one snapshot whose
  // subscription closes at once), so the sidebar's count is already right.
  let countedBeforeVisit = await waitUntil {
    gateways.tasksAvailable
      && gateways.tasks.counts(projectID: nil, filter: .all)[.active] == 2
  }
  #expect(countedBeforeVisit)
  let snapshotsClosed = await waitUntilAsync {
    let follows = (await studio.followTasksCount, await macBook.followTasksCount)
    let active = (await studio.activeTaskFollowCount, await macBook.activeTaskFollowCount)
    return follows == (1, 1) && active == (0, 0)
  }
  #expect(snapshotsClosed)

  // Opening a Tasks screen subscribes every live computer (current Studio and non-current
  // MacBook) and keeps both feeds open.
  gateways.setTasksVisible(true)
  let bothFollowing = await waitUntilAsync {
    let follows = (await studio.followTasksCount, await macBook.followTasksCount)
    let active = (await studio.activeTaskFollowCount, await macBook.activeTaskFollowCount)
    return follows == (2, 2) && active == (1, 1)
  }
  #expect(bothFollowing)
  let abilitiesWhileVisible = (await studio.taskAbilitiesCount, await macBook.taskAbilitiesCount)

  // Leaving Tasks unsubscribes every computer without reading anything again: the board was
  // live until that moment.
  gateways.setTasksVisible(false)
  let bothUnsubscribed = await waitUntilAsync {
    (await studio.activeTaskFollowCount, await macBook.activeTaskFollowCount) == (0, 0)
  }
  #expect(bothUnsubscribed)
  try? await Task.sleep(for: .milliseconds(50))
  #expect((await studio.followTasksCount, await macBook.followTasksCount) == (2, 2))
  #expect(
    (await studio.taskAbilitiesCount, await macBook.taskAbilitiesCount) == abilitiesWhileVisible)

  // A fresh count read is skipped while the last read is recent.
  gateways.refreshTaskCounts()
  try? await Task.sleep(for: .milliseconds(50))
  #expect((await studio.followTasksCount, await macBook.followTasksCount) == (2, 2))

  // Returning to Tasks subscribes both computers again.
  gateways.setTasksVisible(true)
  let bothResubscribed = await waitUntilAsync {
    let follows = (await studio.followTasksCount, await macBook.followTasksCount)
    let active = (await studio.activeTaskFollowCount, await macBook.activeTaskFollowCount)
    return follows == (3, 3) && active == (1, 1)
  }
  #expect(bothResubscribed)
  gateways.setTasksVisible(false)
}

@Test @MainActor
func taskCountsStayRightAfterLeavingTasksWhenTheMacChanges() async throws {
  let setup = try await makeTwoConnectedMacsWithTasks(
    studioTasks: [makeMockTask(id: "iss_1", number: 1, title: "Studio task")],
    macBookTasks: []
  )
  let gateways = setup.gateways
  let counted = await waitUntil { gateways.tasks.counts(filter: .all)[.active] == 1 }
  #expect(counted)

  gateways.setTasksVisible(true)
  let following = await waitUntilAsync { await setup.studio.repo.activeTaskFollowCount == 1 }
  #expect(following)
  gateways.setTasksVisible(false)
  let left = await waitUntilAsync { await setup.studio.repo.activeTaskFollowCount == 0 }
  #expect(left)

  // While nothing follows Studio, two tasks are added there. Once the last read is stale,
  // opening the sidebar (refreshTaskCounts) reads them, and closes that read's subscription.
  await setup.studio.repo.setTasksSnapshot([
    makeMockTask(id: "iss_1", number: 1, title: "Studio task"),
    makeMockTask(id: "iss_2", number: 2, title: "Second"),
    makeMockTask(id: "iss_3", number: 3, title: "Third"),
  ])
  gateways.taskCountsMaxAge = .zero
  gateways.refreshTaskCounts()
  let refreshed = await waitUntil(timeoutMs: 3_000) {
    gateways.tasks.counts(filter: .all)[.active] == 3
  }
  #expect(refreshed)
  let closed = await waitUntilAsync { await setup.studio.repo.activeTaskFollowCount == 0 }
  #expect(closed)
}

@Test @MainActor
func taskCountsRefreshRepeatedlyWithoutEverVisitingTasks() async throws {
  let setup = try await makeTwoConnectedMacsWithTasks(
    studioTasks: [makeMockTask(id: "iss_1", number: 1, title: "One")],
    macBookTasks: []
  )
  let gateways = setup.gateways
  let studio = setup.studio.repo
  let counted = await waitUntil { gateways.tasks.counts(filter: .all)[.active] == 1 }
  #expect(counted)
  gateways.taskCountsMaxAge = .zero

  // Each sidebar open reads again once the last read has finished, never opening Tasks.
  var expected: [NessaTask] = [makeMockTask(id: "iss_1", number: 1, title: "One")]
  for number in 2...3 {
    expected.append(makeMockTask(id: "iss_\(number)", number: number, title: "Task \(number)"))
    await studio.setTasksSnapshot(expected)
    let count = expected.count
    let refreshed = await waitUntil(timeoutMs: 3_000) {
      gateways.refreshTaskCounts()
      return gateways.tasks.counts(filter: .all)[.active] == count
    }
    #expect(refreshed)
  }
  let closed = await waitUntilAsync { await studio.activeTaskFollowCount == 0 }
  #expect(closed)
  #expect(!gateways.tasksVisible)
}

@Test @MainActor
func aSnapshotAfterReconnectClearsTheStoppedPhase() async throws {
  let setup = try await makeTwoConnectedMacsWithTasks(
    studioTasks: [makeMockTask(id: "iss_1", number: 1, title: "Studio task")],
    macBookTasks: [makeMockTask(id: "iss_1", number: 1, title: "MacBook task")]
  )
  let gateways = setup.gateways
  let macBookTasks = try #require(gateways.tasks(for: setup.macBook.id))
  gateways.setTasksVisible(true)
  let live = await waitUntil { macBookTasks.phase == TasksViewModel.Phase.live }
  #expect(live)
  gateways.setTasksVisible(false)

  // MacBook drops while Tasks is hidden: what it holds is marked stopped.
  let store = try #require(gateways.store(for: setup.macBook.id))
  await store.manualDisconnect()
  macBookTasks.markDisconnected(scope: store.deliveryScopeRevision)
  #expect(macBookTasks.phase == TasksViewModel.Phase.offline(TaskCopy.stopped))

  // Back on a live connection, the hidden snapshot read clears "stopped" before Tasks reopens.
  await store.reconnectLinked()
  await store.settled()
  let cleared = await waitUntil(timeoutMs: 3_000) {
    store.connected && macBookTasks.phase == TasksViewModel.Phase.idle
      && macBookTasks.board["iss_1"] != nil
  }
  #expect(cleared)
}

@Test @MainActor
func reconnectResubscribesTasksExactlyOnce() async throws {
  let setup = try await makeTwoConnectedMacsWithTasks(
    studioTasks: [makeMockTask(id: "iss_1", number: 1, title: "Studio task")],
    macBookTasks: [makeMockTask(id: "iss_1", number: 1, title: "MacBook task")]
  )
  let gateways = setup.gateways
  let macBook = setup.macBook.repo
  gateways.setTasksVisible(true)
  let following = await waitUntilAsync {
    let active = await macBook.activeTaskFollowCount
    return active == 1
      && gateways.tasks(for: setup.macBook.id)?.phase == TasksViewModel.Phase.live
  }
  #expect(following)
  let followsBefore = await macBook.followTasksCount

  await gateways.reconnect(GatewayEntryKey(setup.macBook.desktop.id))
  let resubscribed = await waitUntilAsync {
    let follows = await macBook.followTasksCount
    let active = await macBook.activeTaskFollowCount
    return follows == followsBefore + 1 && active == 1
      && gateways.store(for: setup.macBook.id)?.connected == true
  }
  #expect(resubscribed)
  try? await Task.sleep(for: .milliseconds(100))
  #expect(await macBook.followTasksCount == followsBefore + 1)
  #expect(await macBook.activeTaskFollowCount == 1)
  gateways.setTasksVisible(false)
}

@Test @MainActor
func removedComputersTaskFollowIsCancelled() async throws {
  let setup = try await makeTwoConnectedMacsWithTasks(
    studioTasks: [makeMockTask(id: "iss_1", number: 1, title: "Studio task")],
    macBookTasks: [makeMockTask(id: "iss_1", number: 1, title: "MacBook task")]
  )
  let gateways = setup.gateways
  gateways.setTasksVisible(true)
  let following = await waitUntilAsync {
    let macBookActive = await setup.macBook.repo.activeTaskFollowCount
    let studioActive = await setup.studio.repo.activeTaskFollowCount
    return macBookActive == 1 && studioActive == 1
  }
  #expect(following)

  // MacBook is forgotten: its feed ends; Studio's keeps going.
  await gateways.sync(
    desktops: [setup.studio.desktop], currentDesktopID: setup.studio.desktop.id,
    organization: nil, instance: "phone-1")
  let cancelled = await waitUntilAsync { await setup.macBook.repo.activeTaskFollowCount == 0 }
  #expect(cancelled)
  #expect(await setup.studio.repo.activeTaskFollowCount == 1)
  #expect(gateways.tasks[GatewayItemID(gateway: setup.macBook.id, raw: "iss_1")] == nil)
  gateways.setTasksVisible(false)
}

@Test @MainActor
func scopeChangeDropsAComputersTasksBeforeReadingTheNewScope() async throws {
  let setup = try await makeTwoConnectedMacsWithTasks(
    studioTasks: [makeMockTask(id: "iss_1", number: 1, title: "Studio task")],
    macBookTasks: [makeMockTask(id: "iss_old", number: 7, title: "Old account task")]
  )
  let gateways = setup.gateways
  let macBookTasks = try #require(gateways.tasks(for: setup.macBook.id))
  let read = await waitUntil { macBookTasks.board["iss_old"] != nil }
  #expect(read)

  // Another account on MacBook: a real delivery-scope change, then the view's scope callback.
  await setup.macBook.repo.setTasksSnapshot([
    makeMockTask(id: "iss_new", number: 1, title: "New account task")
  ])
  let store = try #require(gateways.store(for: setup.macBook.id))
  let scopeBefore = store.deliveryScopeRevision
  await store.connect(address: "mock://macbook", credential: "other", instance: "phone-1")
  #expect(store.deliveryScopeRevision > scopeBefore)
  gateways.noteScopeChange()

  // The old account's task is gone at once, and only the new scope's tasks come back.
  #expect(macBookTasks.board["iss_old"] == nil)
  let reread = await waitUntil { macBookTasks.board["iss_new"] != nil }
  #expect(reread)
  #expect(macBookTasks.board["iss_old"] == nil)
  #expect(gateways.tasks(for: setup.studio.id)?.board["iss_1"] != nil)
}

@Test @MainActor
func leavingTasksClearsATaskErrorSoItNeverShowsLater() async throws {
  let setup = try await makeTwoConnectedMacsWithTasks(studioTasks: [], macBookTasks: [])
  let gateways = setup.gateways
  gateways.setTasksVisible(true)
  let macBookTasks = try #require(gateways.tasks(for: setup.macBook.id))
  let ready = await waitUntil { macBookTasks.abilities.contains(.create) }
  #expect(ready)
  await setup.macBook.repo.setFailTaskCreates(true)
  _ = await macBookTasks.create(NessaTaskDraft(projectID: NessaChannel.defaultID, title: "Fails"))
  #expect(macBookTasks.error != nil)

  gateways.setTasksVisible(false)
  #expect(macBookTasks.error == nil)
  #expect(gateways.taskError() == nil)
}

@Test @MainActor
func newTaskStillOffersTheChooserWhenTheChosenMacGoesOffline() async throws {
  let setup = try await makeTwoConnectedMacsWithTasks(studioTasks: [], macBookTasks: [])
  let gateways = setup.gateways
  let ready = await waitUntil {
    gateways.tasks(for: setup.studio.id)?.abilities.contains(.create) == true
      && gateways.tasks(for: setup.macBook.id)?.abilities.contains(.create) == true
  }
  #expect(ready)
  gateways.setLastUsedComputer(setup.macBook.id)
  let model = NewTaskModel(gateways: gateways)
  guard case .ready(let before) = model.resolution else {
    Issue.record("Expected the last-used MacBook to be the default")
    return
  }
  #expect(before.gateway == setup.macBook.id)

  // The last-used MacBook goes offline while Studio stays live.
  let macBookStore = try #require(gateways.store(for: setup.macBook.id))
  await macBookStore.manualDisconnect()
  #expect(!macBookStore.connected)

  // Home's default rule: a last-used Mac that isn't connected yields to the only connected
  // one, which the sheet's chooser chip shows and lets the person change.
  #expect(model.canCreate)
  #expect(model.canChooseComputer)
  #expect(model.start()?.gateway == setup.studio.id)
  model.sheetDestination = nil

  // A Mac the person picked (or filtered to) that went offline is never swapped out: New task
  // is still offered, and it asks, saying why, instead of opening anywhere.
  for pick in [true, false] {
    if pick {
      model.target.picked = setup.macBook.id
    } else {
      model.target.picked = nil
      gateways.setFilter(.one(setup.macBook.id))
    }
    #expect(model.canCreate)
    #expect(model.blockedReason == "MacBook isn’t connected")
    #expect(model.start() == nil)
    #expect(model.asking)
    #expect(model.sheetDestination == nil)
    model.cancelAsk()
  }
  #expect(!model.canCreate(on: setup.macBook.id))
  #expect(model.canCreate(on: setup.studio.id))

  // Picking Studio opens the sheet there; MacBook stays last used until a task is made.
  let chosen = model.choose(setup.studio.id)
  #expect(chosen?.gateway == setup.studio.id)
  #expect(model.sheetDestination?.gateway == setup.studio.id)
  #expect(gateways.lastUsedComputer == setup.macBook.id)

  // Inside the sheet, switching to the offline MacBook is refused; the sheet keeps Studio.
  model.switchSheet(to: setup.macBook.id)
  #expect(model.sheetDestination?.gateway == setup.studio.id)
}

@Test @MainActor
func newTaskSheetCanMoveToAnotherComputerBeforeCreating() async throws {
  let setup = try await makeTwoConnectedMacsWithTasks(studioTasks: [], macBookTasks: [])
  let gateways = setup.gateways
  let ready = await waitUntil {
    gateways.tasks(for: setup.studio.id)?.abilities.contains(.create) == true
      && gateways.tasks(for: setup.macBook.id)?.abilities.contains(.create) == true
  }
  #expect(ready)
  gateways.setLastUsedComputer(setup.studio.id)
  let model = NewTaskModel(gateways: gateways)
  #expect(model.start()?.gateway == setup.studio.id)

  model.switchSheet(to: setup.macBook.id)
  let destination = try #require(model.sheetDestination)
  #expect(destination.gateway == setup.macBook.id)
  let created = await model.create(
    NessaTaskDraft(projectID: NessaChannel.defaultID, title: "On MacBook"), on: destination)
  #expect(created != nil)
  #expect(await setup.macBook.repo.createdTaskDrafts.count == 1)
  #expect(await setup.studio.repo.createdTaskDrafts.isEmpty)
  #expect(gateways.lastUsedComputer == setup.macBook.id)
}

@MainActor
private func waitUntilAsync(
  timeout: Duration = .seconds(3),
  _ condition: () async -> Bool
) async -> Bool {
  let deadline = ContinuousClock.now + timeout
  while ContinuousClock.now < deadline {
    if await condition() { return true }
    try? await Task.sleep(for: .milliseconds(10))
  }
  return await condition()
}

@Test @MainActor
func nonCurrentMacTaskScreenGetsLiveUpdatesAndShowsItsOwnError() async throws {
  let setup = try await makeTwoConnectedMacsWithTasks(
    studioTasks: [makeMockTask(id: "iss_1", number: 1, title: "Studio task", changeSeq: 1)],
    macBookTasks: [makeMockTask(id: "iss_1", number: 1, title: "MacBook v1", changeSeq: 1)]
  )
  let gateways = setup.gateways
  gateways.setTasksVisible(true)

  // Live, not just read: a snapshot may fill the board before the feed is open.
  let loaded = await waitUntil {
    gateways.tasks(for: setup.macBook.id)?.board["iss_1"]?.title == "MacBook v1"
      && gateways.tasks(for: setup.macBook.id)?.phase == TasksViewModel.Phase.live
  }
  #expect(loaded)

  // MacBook is NOT the current Mac, yet live updates arrive on its TasksViewModel and merged boards.
  #expect(gateways.currentDestination.tasks !== gateways.tasks(for: setup.macBook.id))
  await setup.macBook.repo.emitTaskChanges([
    makeMockTask(id: "iss_1", number: 1, title: "MacBook v2", changeSeq: 2)
  ])
  let updated = await waitUntil {
    gateways.tasks(for: setup.macBook.id)?.board["iss_1"]?.title == "MacBook v2"
      && gateways.tasks[GatewayItemID(gateway: setup.macBook.id, raw: "iss_1")]?.title
        == "MacBook v2"
  }
  #expect(updated)

  // A failing action on non-current MacBook sets MacBook's error (surfaced on that screen),
  // never leaking onto the current Mac's TasksViewModel.
  await setup.macBook.repo.setFailTaskMoves(true)
  let macBookTasks = try #require(gateways.tasks(for: setup.macBook.id))
  await macBookTasks.setStatus(.done, of: "iss_1")

  #expect(macBookTasks.error != nil)
  #expect(gateways.currentDestination.tasks.error == nil)
  let pendingError = gateways.taskError(for: setup.macBook.id)
  #expect(pendingError?.gatewayID == setup.macBook.id)
  #expect(pendingError?.message == macBookTasks.error)

  gateways.clearTaskError(for: setup.macBook.id)
  #expect(macBookTasks.error == nil)
  #expect(gateways.taskError(for: setup.macBook.id) == nil)
}

@Test @MainActor
func computerFilterAppliesToMergedTasksAndCounts() async throws {
  let setup = try await makeTwoConnectedMacsWithTasks(
    studioTasks: [
      makeMockTask(id: "iss_12", number: 12, title: "Studio #12", updatedAtMs: 200)
    ],
    macBookTasks: [
      makeMockTask(id: "iss_12", number: 12, title: "MacBook #12", updatedAtMs: 100)
    ]
  )
  let gateways = setup.gateways
  gateways.setTasksVisible(true)

  let loaded = await waitUntil {
    gateways.tasks.counts(filter: .all)[.active] == 2
  }
  #expect(loaded)

  // All filter shows both distinct colliding #12 tasks.
  let allItems = gateways.tasks.groups(tab: .active, filter: gateways.shownFilter).flatMap(\.tasks)
  #expect(allItems.count == 2)
  #expect(Set(allItems.map(\.id)).count == 2)

  // Filtering to MacBook narrows groups and counts to MacBook only.
  gateways.setFilter(.one(setup.macBook.id))
  let filteredItems = gateways.tasks.groups(tab: .active, filter: gateways.shownFilter)
    .flatMap(\.tasks)
  #expect(filteredItems.map(\.gateway) == [setup.macBook.id])
  #expect(filteredItems.map(\.value.title) == ["MacBook #12"])
  #expect(gateways.tasks.counts(filter: gateways.shownFilter)[.active] == 1)
}

@Test @MainActor
func taskDetailActionsHitTheOwningStore() async throws {
  let setup = try await makeTwoConnectedMacsWithTasks(
    studioTasks: [
      makeMockTask(
        id: "iss_1", number: 1, status: .working, title: "Studio work", leadThreadID: "t-studio")
    ],
    macBookTasks: [
      makeMockTask(
        id: "iss_1", number: 1, status: .working, title: "MacBook work", leadThreadID: "t-macbook")
    ]
  )
  let gateways = setup.gateways
  gateways.setTasksVisible(true)

  let loaded = await waitUntil {
    gateways.tasks(for: setup.studio.id)?.phase == TasksViewModel.Phase.live
      && gateways.tasks(for: setup.macBook.id)?.phase == TasksViewModel.Phase.live
  }
  #expect(loaded)

  // Resolve route to non-current MacBook's task with colliding raw id "iss_1".
  let routeID = GatewayItemID(gateway: setup.macBook.id, raw: "iss_1")
  let owner = try #require(gateways.destination(for: routeID.gateway))
  #expect(owner.tasks !== gateways.currentDestination.tasks)

  // Hand off (.working -> .todo uses .releaseLead), edit priority, move to done, and comment.
  await owner.tasks.setStatus(.todo, of: routeID.raw)
  await owner.tasks.setPriority(.urgent, of: routeID.raw)
  await owner.tasks.setStatus(.done, of: routeID.raw)
  let commented = await owner.tasks.comment(
    "Looks good", on: routeID.raw, author: NessaTaskActor(kind: .person, id: "you"))
  #expect(commented)

  let macBookMoves = await setup.macBook.repo.movedTasks
  #expect(macBookMoves.count == 2)
  #expect(macBookMoves[0].taskID == "iss_1" && macBookMoves[0].move == NessaTaskMove.releaseLead)
  #expect(
    macBookMoves[1].taskID == "iss_1" && macBookMoves[1].move == NessaTaskMove.setStatus(.close))
  let macBookPriorities = await setup.macBook.repo.priorityUpdates
  #expect(macBookPriorities.count == 1 && macBookPriorities[0].priority == .urgent)
  let macBookComments = await setup.macBook.repo.commentedTasks
  #expect(macBookComments.count == 1 && macBookComments[0].body == "Looks good")

  // Current Mac (Studio) was never touched.
  #expect(await setup.studio.repo.movedTasks.isEmpty)
  #expect(await setup.studio.repo.priorityUpdates.isEmpty)
  #expect(await setup.studio.repo.commentedTasks.isEmpty)
}

@Test @MainActor
func newTaskChooserAsksNeverFallsBackAndRemembersLastUsedOnlyAfterSuccess() async throws {
  let setup = try await makeTwoConnectedMacsWithTasks(
    studioTasks: [],
    macBookTasks: []
  )
  let gateways = setup.gateways
  let abilitiesReady = await waitUntil {
    gateways.tasks(for: setup.studio.id)?.abilities.contains(.create) == true
      && gateways.tasks(for: setup.macBook.id)?.abilities.contains(.create) == true
  }
  #expect(abilitiesReady)

  let model = NewTaskModel(gateways: gateways)

  // 2 connected Macs, filter .all, no lastUsed -> .ask; never silently picks a Mac.
  guard case .ask = model.resolution else {
    Issue.record("Expected .ask with two connected Macs and no filter/lastUsed")
    return
  }
  #expect(model.canCreate)
  #expect(model.start() == nil)
  #expect(model.asking == true)
  #expect(model.sheetDestination == nil)
  #expect(gateways.lastUsedComputer == nil)

  // Cancelling leaves lastUsed untouched.
  model.cancelAsk()
  #expect(model.asking == false)
  #expect(gateways.lastUsedComputer == nil)

  // Choosing MacBook opens the sheet targeting MacBook, but still does NOT set lastUsed yet.
  let chosen = model.choose(setup.macBook.id)
  #expect(chosen?.gateway == setup.macBook.id)
  #expect(model.sheetDestination?.gateway == setup.macBook.id)
  #expect(gateways.lastUsedComputer == nil)

  // A failed create does NOT update lastUsedComputer.
  await setup.macBook.repo.setFailTaskCreates(true)
  let draft = NessaTaskDraft(projectID: NessaChannel.defaultID, title: "Ship Slice 8")
  let failed = await model.create(draft, on: try #require(chosen))
  #expect(failed == nil)
  #expect(gateways.lastUsedComputer == nil)
  #expect(gateways.tasks(for: setup.macBook.id)?.error != nil)
  gateways.clearTaskError(for: setup.macBook.id)

  // A successful create hits MacBook's repo (not Studio) and NOW updates lastUsedComputer.
  await setup.macBook.repo.setFailTaskCreates(false)
  let created = await model.create(draft, on: try #require(chosen))
  #expect(created != nil)
  #expect(gateways.lastUsedComputer == setup.macBook.id)
  #expect(await setup.macBook.repo.createdTaskDrafts.count == 2)
  #expect(await setup.studio.repo.createdTaskDrafts.isEmpty)

  // When the chosen computer is unavailable, NewTaskModel never falls back to another Mac.
  let missingID = try #require(GatewayID(rawValue: "gw-offline"))
  let fixedUnavailable = NewTaskModel(gateways: gateways, fixedGateway: missingID)
  guard case .unavailable(let id) = fixedUnavailable.resolution else {
    Issue.record("Expected .unavailable for missing gateway")
    return
  }
  #expect(id == missingID)
  #expect(!fixedUnavailable.canCreate)
  #expect(fixedUnavailable.start() == nil)
  #expect(fixedUnavailable.sheetDestination == nil)
  #expect(await setup.studio.repo.createdTaskDrafts.isEmpty)
}
