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
  let tasksSnapshot: [NessaTask]
  private var activeLease: GatewayConnectionLease?
  private var remainingConnectFailures: [Error]
  private var failAuthenticatedSession: Bool
  private(set) var connectCount = 0
  private(set) var retireCount = 0
  private(set) var disconnectCount = 0
  private(set) var followCount = 0
  private(set) var taskAbilitiesCount = 0
  private(set) var followTasksCount = 0

  init(
    gatewayID: String? = "gw-default",
    inner: MockRepository = MockRepository(),
    connectFailures: [Error] = [],
    failAuthenticatedSession: Bool = false,
    taskAbilities: NessaTaskAbilities = [.follow],
    tasksSnapshot: [NessaTask] = []
  ) {
    self.inner = inner
    self.reportedGatewayID = gatewayID
    self.remainingConnectFailures = connectFailures
    self.failAuthenticatedSession = failAuthenticatedSession
    self.taskAbilitiesOffered = taskAbilities
    self.tasksSnapshot = tasksSnapshot
  }

  nonisolated var attachmentPolicy: AttachmentPolicy { inner.attachmentPolicy }

  func enqueueConnectFailure(_ error: Error) {
    remainingConnectFailures.append(error)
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
    let snapshot = tasksSnapshot
    let changes = AsyncThrowingStream<[NessaTask], Error> { continuation in
      continuation.finish()
    }
    return NessaTaskFeed(snapshot: snapshot, changes: changes)
  }

  func readTask(_ id: String) async throws -> NessaTaskDetail {
    throw NessaGatewayError.disconnected
  }

  func createTask(_ draft: NessaTaskDraft) async throws -> NessaTask {
    throw NessaGatewayError.disconnected
  }

  func moveTask(_ task: NessaTask, by move: NessaTaskMove) async throws -> NessaTask {
    throw NessaGatewayError.disconnected
  }

  func setPriority(_ priority: NessaTaskPriority, of task: NessaTask) async throws -> NessaTask {
    throw NessaGatewayError.disconnected
  }

  func comment(_ body: String, on taskID: String) async throws -> NessaTaskCommentReceipt {
    throw NessaGatewayError.disconnected
  }

  // MARK: - MessagingRepository

  func agents() async throws -> [AgentProfile] { try await inner.agents() }
  func channels() async throws -> [NessaChannel] { try await inner.channels() }
  func list() async throws -> NessaConversationList { try await inner.list() }
  func listArchived() async throws -> NessaConversationList { try await inner.listArchived() }
  func setArchived(_ archived: Bool, conversationID: String) async throws {
    try await inner.setArchived(archived, conversationID: conversationID)
  }
  func read(_ id: String) async throws -> NessaConversationView { try await inner.read(id) }
  func create(agent: String?, model: String?) async throws -> String {
    try await inner.create(agent: agent, model: model)
  }
  func create(agent: String?, model: String?, channel: String?) async throws -> String {
    try await inner.create(agent: agent, model: model, channel: channel)
  }
  func send(_ text: String, attachments: [DraftAttachment], conversationID: String) async throws
    -> String
  {
    try await inner.send(text, attachments: attachments, conversationID: conversationID)
  }
  func imageData(for attachment: NessaStoredAttachment) async throws -> Data? {
    try await inner.imageData(for: attachment)
  }
  func answer(
    _ permission: NessaPermission, option: NessaPermission.Option, conversationID: String
  ) async throws {
    try await inner.answer(permission, option: option, conversationID: conversationID)
  }
  func delete(_ conversationID: String) async throws {
    try await inner.delete(conversationID)
  }

  func follow(_ id: String?, after: ConversationCursor?) async throws
    -> AsyncThrowingStream<ConversationUpdate, Error>
  {
    followCount += 1
    return try await inner.follow(id, after: after)
  }

  func waitingReviews() async -> AsyncStream<WaitingReviews> {
    await inner.waitingReviews()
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

// MARK: - Single-live switching & precedence

@Test @MainActor
func onlyOneGatewayIsLiveAtATimeAndSwitchingClosesOldAndMountsNew() async {
  let macA = makeDesktop(name: "Studio", linkedAtMs: 1_000)
  let macB = makeDesktop(name: "MacBook", linkedAtMs: 2_000)
  let keyA = GatewayEntryKey(macA.id)
  let keyB = GatewayEntryKey(macB.id)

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
        preferences: InMemoryChatPreferences(),
        recovery: ConnectionRecovery(waiting: ImmediateRecoveryWait()),
        admit: admit,
        onConnectionRetired: onRetire
      )
    }
  )

  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macA.id, organization: nil, instance: "phone-1")

  let storeA = gateways.store(for: keyA)
  #expect(storeA != nil)
  #expect(gateways.current === storeA)
  #expect(storeA?.connected == true)
  #expect(gateways.store(for: keyB) == nil)
  #expect(await repoA.connectCount == 1)
  #expect(await repoB.connectCount == 0)

  // Switch current Mac from A to B: A must be closed (suspended) and B entered.
  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macB.id, organization: nil, instance: "phone-1",
    asked: true)

  let storeB = gateways.store(for: keyB)
  #expect(storeB != nil)
  #expect(storeB !== storeA)
  #expect(gateways.current === storeB)
  #expect(storeA?.connected == false)
  #expect(storeB?.connected == true)
  #expect(await repoA.retireCount == 1)
  #expect(await repoB.connectCount == 1)

  // Switch back to A (even non-explicitly): B closes, reused storeA reconnects cleanly.
  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macA.id, organization: nil, instance: "phone-1",
    asked: false)

  #expect(gateways.current === storeA)
  #expect(storeB?.connected == false)
  #expect(storeA?.connected == true)
  #expect(await repoB.retireCount == 1)
  #expect(await repoA.connectCount == 2)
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

  let initialToken = gateways.activeConnectionToken
  await gateways.sync(
    desktops: [mac], currentDesktopID: mac.id, organization: nil, instance: "phone-1")

  // Recovery runs automatically on the store and succeeds without being killed by the registry.
  let recovered = await waitUntil { gateways.current.connected }
  #expect(recovered)
  #expect(await repo.connectCount >= 2)
  let recoveredToken = gateways.activeConnectionToken
  #expect(recoveredToken != initialToken)

  // Manual disconnect followed by reconnectLinked advances activeConnectionToken again.
  await gateways.current.manualDisconnect()
  #expect(!gateways.current.connected)
  let disconnectedToken = gateways.activeConnectionToken
  #expect(disconnectedToken != recoveredToken)

  await gateways.current.reconnectLinked()
  await gateways.current.settled()
  #expect(gateways.current.connected)
  #expect(gateways.activeConnectionToken != disconnectedToken)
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
  #expect(await repoB.retireCount == 1)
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
  await gateways.currentTasks.follow(
    scope: gateways.current.deliveryScopeRevision, connected: gateways.current.connected)

  #expect(gateways.currentTasks.available)
  #expect(gateways.currentTasks.abilities == [.follow, .create])
  #expect(gateways.currentTasks.board["t-a"]?.title == "Studio task")
  #expect(await repoA.taskAbilitiesCount == 1)

  // Switch to Mac B: currentTasks switches to Mac B's client and follows Mac B's tasks.
  await gateways.sync(
    desktops: [macA, macB], currentDesktopID: macB.id, organization: nil, instance: "phone-1",
    asked: true)
  await gateways.currentTasks.follow(
    scope: gateways.current.deliveryScopeRevision, connected: gateways.current.connected)

  #expect(gateways.currentTasks.available)
  #expect(gateways.currentTasks.abilities == [.follow])
  #expect(gateways.currentTasks.board["t-b"]?.title == "MacBook task")
  #expect(gateways.currentTasks.board["t-a"] == nil)
  #expect(await repoB.taskAbilitiesCount == 1)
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
