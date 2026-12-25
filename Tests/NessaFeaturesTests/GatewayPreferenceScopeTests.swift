import Foundation
import Testing

@testable import NessaFeatures

private final class PreferenceScopeExchange: GatewayProductExchange, @unchecked Sendable {
  private let readyData: Data
  init(readyData: Data = Data()) { self.readyData = readyData }
  func ready() async throws -> Data { readyData }
  func request(method: String, parameters: Data) async throws -> Data { Data() }
  func events() async throws -> [Data] { [] }
  func requestClose() {}
  func close() async -> GatewayProductCloseObservation {
    GatewayProductCloseObservation(released: true, failure: nil)
  }
}

private actor PreferenceScopeOpener: LinkedProductOpening {
  private let readyData: Data
  private(set) var openCount = 0
  init(readyData: Data = Data()) { self.readyData = readyData }
  func open(_ desktop: LinkedDesktop, instance: String) async throws -> any GatewayProductExchange {
    openCount += 1
    return PreferenceScopeExchange(readyData: readyData)
  }
}

private struct PreferenceScopeHostedOpener: HostedProductOpening {
  func open(_ organization: HostedOrganization, instance: String) async throws
    -> any GatewayProductExchange
  {
    PreferenceScopeExchange()
  }
}

private actor PreferenceScopeDesktopStore: LinkedDesktopStoring {
  private var desktops: [LinkedDesktop]
  init(_ desktop: LinkedDesktop? = nil) { self.desktops = desktop.map { [$0] } ?? [] }
  func load() async throws -> [LinkedDesktop] { desktops }
  func save(_ desktop: LinkedDesktop) async throws {
    if let i = desktops.firstIndex(where: { $0.id == desktop.id }) {
      desktops[i] = desktop
    } else {
      desktops.append(desktop)
    }
  }
  func remove(_ id: UUID) async throws {
    desktops.removeAll { $0.id == id }
  }
  func remember(_ reach: DesktopReach, for id: UUID) async throws {
    guard let i = desktops.firstIndex(where: { $0.id == id }) else { return }
    desktops[i] = desktops[i].learning(reach)
  }
  func bind(gatewayID: String, for id: UUID) async throws {
    guard let i = desktops.firstIndex(where: { $0.id == id }) else { return }
    desktops[i] = desktops[i].binding(gatewayID: gatewayID)
  }
  func update(address: String?, relay: String?, for id: UUID) async throws {
    guard let i = desktops.firstIndex(where: { $0.id == id }) else { return }
    desktops[i] = desktops[i].updating(address: address, relay: relay)
  }
}

private struct UnusedGatewayFinder: GatewayFinding {
  func find(within seconds: Double) async -> [FoundGateway] { [] }
}

private struct UnusedDesktopLocations: LinkedDesktopLocating {
  func prepare(id: UUID, address: String) async throws -> RetainedSessionLocation {
    RetainedSessionLocation(root: "/tmp", directory: "/tmp/unused", address: address)
  }
  func discard(id: UUID) async {}
}

private struct UnusedSessionFactory: RetainedSessionFactory {
  func open(_ location: RetainedSessionLocation) async throws -> any RetainedSession {
    throw NessaGatewayError.disconnected
  }
}

private actor PreferenceScopeRepository: MessagingRepository, LinkedProductConnecting,
  AuthenticatedGatewaySessionProviding
{
  private let gatewayID: String?
  private var offline: Bool
  private let callExchangeReady: Bool
  private(set) var connectLinkedCount = 0
  private let lease = GatewayConnectionLease()
  init(gatewayID: String?, offline: Bool = false, callExchangeReady: Bool = false) {
    self.gatewayID = gatewayID
    self.offline = offline
    self.callExchangeReady = callExchangeReady
  }
  func setOffline(_ value: Bool) { offline = value }
  func connect(address: String, credential: String, instance: String) async throws {}
  func connectLinked(_ exchange: any GatewayProductExchange, scope: PhoneCacheScope) async throws
    -> GatewayConnectionLease
  {
    connectLinkedCount += 1
    if offline { throw NessaGatewayError.disconnected }
    if callExchangeReady {
      _ = try await exchange.ready()
    }
    return lease
  }
  func drainLinked() async throws {}
  func authenticatedSession(for lease: GatewayConnectionLease) async throws
    -> AuthenticatedGatewaySession
  {
    guard let gatewayID else { throw NessaGatewayError.incompatibleProtocol }
    return AuthenticatedGatewaySession(
      connection: lease,
      snapshot: GatewaySessionSnapshot(
        identity: GatewaySessionSnapshot.Identity(
          gatewayID: gatewayID, principalID: "owner", organizationID: "org",
          membershipID: "m", credentialID: "c", audienceID: "a"),
        expiresAt: nil, grants: [], methods: []))
  }
  func list() async throws -> NessaConversationList {
    NessaConversationList(
      conversations: [
        NessaConversation(
          conversationId: "chat-a", title: "Chat A", preview: nil, updatedAtMs: 2, running: false),
        NessaConversation(
          conversationId: "chat-b", title: "Chat B", preview: nil, updatedAtMs: 1, running: false),
      ],
      complete: true)
  }
  func listArchived() async throws -> NessaConversationList {
    NessaConversationList(conversations: [], complete: true)
  }
  func setArchived(_ archived: Bool, conversationID: String) async throws {}
  func read(_ id: String) async throws -> NessaConversationView {
    throw NessaGatewayError.disconnected
  }
  func create(agent: String?, model: String?) async throws -> String { "created" }
  func create(
    conversationID: String, agent: String?, model: String?, channel: String?
  ) async throws -> String { conversationID }
  func send(
    _ text: String, attachments: [DraftAttachment], conversationID: String
  ) async throws -> String { "m1" }
  func delete(_ id: String) async throws {}
  func answer(
    _ permission: NessaPermission, option: NessaPermission.Option, conversationID: String
  ) async throws {}
  func disconnect() async {}
}

@Test func preferenceScopeResolvesGatewayThenLinkedDesktopThenLegacy() {
  let id = UUID()
  #expect(
    GatewayPreferenceScope.resolve(
      gatewayID: "gw-1", linkedDesktopID: id, address: "", instance: "phone"
    ).rawValue == "gw:gw-1")
  #expect(
    GatewayPreferenceScope.resolve(
      gatewayID: nil, linkedDesktopID: id, address: "", instance: "phone"
    ).rawValue == "linked-desktop:\(id.uuidString.lowercased())")
  #expect(
    GatewayPreferenceScope.resolve(
      gatewayID: "", linkedDesktopID: id, address: "", instance: "phone"
    ).rawValue == "linked-desktop:\(id.uuidString.lowercased())")
  #expect(
    GatewayPreferenceScope.resolve(
      gatewayID: nil, linkedDesktopID: nil, address: "wss://one/session", instance: "phone"
    ).rawValue == "wss://one/session:phone")
}

@Test @MainActor
func twoRelayOnlyMacsKeepSeparatePins() async {
  let preferences = InMemoryChatPreferences()
  let opener = PreferenceScopeOpener()

  let macA = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "nk-a", address: "", receiver: "r-a",
    linkedAtMs: 1, relay: "relay.nessa.dev:443", nativeKey: "nk-a")
  let macB = LinkedDesktop(
    id: UUID(), name: "MacBook", gateway: "nk-b", address: "", receiver: "r-b",
    linkedAtMs: 2, relay: "relay.nessa.dev:443", nativeKey: "nk-b")

  let storeA = MessagesViewModel(
    service: MessagingService(repository: PreferenceScopeRepository(gatewayID: "gw-studio")),
    credentials: InMemoryCredentialStore(),
    preferences: preferences)
  await storeA.connectLinked(macA, instance: "phone", products: opener)
  storeA.togglePin("chat-a")
  #expect(storeA.pinnedChats == ["chat-a"])

  let storeB = MessagesViewModel(
    service: MessagingService(repository: PreferenceScopeRepository(gatewayID: "gw-macbook")),
    credentials: InMemoryCredentialStore(),
    preferences: preferences)
  await storeB.connectLinked(macB, instance: "phone", products: opener)
  #expect(storeB.pinnedChats.isEmpty)
  storeB.togglePin("chat-b")
  #expect(storeB.pinnedChats == ["chat-b"])

  // Reconnecting to Mac A still sees only Mac A's pins.
  let storeAReloaded = MessagesViewModel(
    service: MessagingService(repository: PreferenceScopeRepository(gatewayID: "gw-studio")),
    credentials: InMemoryCredentialStore(),
    preferences: preferences)
  await storeAReloaded.connectLinked(macA.binding(gatewayID: "gw-studio"), instance: "phone", products: opener)
  #expect(storeAReloaded.pinnedChats == ["chat-a"])
}

@Test @MainActor
func twoRelayOnlyMacsWithoutGatewayIDKeepSeparatePinsByDesktopUUID() async {
  let preferences = InMemoryChatPreferences()
  let opener = PreferenceScopeOpener()

  let macA = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "nk-a", address: "", receiver: "r-a",
    linkedAtMs: 1, relay: "relay.nessa.dev:443", nativeKey: "nk-a")
  let macB = LinkedDesktop(
    id: UUID(), name: "MacBook", gateway: "nk-b", address: "", receiver: "r-b",
    linkedAtMs: 2, relay: "relay.nessa.dev:443", nativeKey: "nk-b")

  let storeA = MessagesViewModel(
    service: MessagingService(repository: PreferenceScopeRepository(gatewayID: nil)),
    credentials: InMemoryCredentialStore(),
    preferences: preferences)
  await storeA.connectLinked(macA, instance: "phone", products: opener)
  storeA.togglePin("chat-a")
  #expect(storeA.pinnedChats == ["chat-a"])

  let storeB = MessagesViewModel(
    service: MessagingService(repository: PreferenceScopeRepository(gatewayID: nil)),
    credentials: InMemoryCredentialStore(),
    preferences: preferences)
  await storeB.connectLinked(macB, instance: "phone", products: opener)
  #expect(storeB.pinnedChats.isEmpty)
}

@Test @MainActor
func legacyBucketMigratesExactlyOnceAndDeletesLegacyKeys() {
  let preferences = InMemoryChatPreferences()
  let legacy = GatewayPreferenceScope.legacy(address: "", instance: "phone")
  let target = GatewayPreferenceScope.gateway("gw-1")

  preferences.save(["chat-1", "chat-2"], forKey: legacy.pinKey)
  preferences.save(["codex": "chat-1"], forKey: legacy.threadKey)
  preferences.save(["chat-1": "codex"], forKey: legacy.identityKey)
  preferences.save(["m1": "👍"], forKey: legacy.reactionKey)
  preferences.save(["m2": "m1"], forKey: legacy.replyKey)
  preferences.save(["chat-2"], forKey: legacy.unreadKey)
  preferences.save(["chat-1"], forKey: legacy.mutedKey)

  GatewayPreferenceScope.migrateLegacyBucket(
    address: "", instance: "phone", toGatewayID: "gw-1", in: preferences)

  #expect(preferences.strings(forKey: target.pinKey) == ["chat-1", "chat-2"])
  #expect(preferences.mapping(forKey: target.threadKey) == ["codex": "chat-1"])
  #expect(preferences.mapping(forKey: target.identityKey) == ["chat-1": "codex"])
  #expect(preferences.mapping(forKey: target.reactionKey) == ["m1": "👍"])
  #expect(preferences.mapping(forKey: target.replyKey) == ["m2": "m1"])
  #expect(preferences.strings(forKey: target.unreadKey) == ["chat-2"])
  #expect(preferences.strings(forKey: target.mutedKey) == ["chat-1"])

  #expect(preferences.strings(forKey: legacy.pinKey) == nil)
  #expect(preferences.mapping(forKey: legacy.threadKey) == nil)
  #expect(preferences.mapping(forKey: legacy.identityKey) == nil)
  #expect(preferences.mapping(forKey: legacy.reactionKey) == nil)
  #expect(preferences.mapping(forKey: legacy.replyKey) == nil)
  #expect(preferences.strings(forKey: legacy.unreadKey) == nil)
  #expect(preferences.strings(forKey: legacy.mutedKey) == nil)
  #expect(
    preferences.strings(forKey: GatewayPreferenceScope.migrationMarkerKey(forGatewayID: "gw-1"))
      != nil)

  // Mutate target and re-seed legacy: a second migration call must be a no-op.
  preferences.save(["chat-3"], forKey: target.pinKey)
  preferences.save(["stale-pin"], forKey: legacy.pinKey)
  GatewayPreferenceScope.migrateLegacyBucket(
    address: "", instance: "phone", toGatewayID: "gw-1", in: preferences)
  #expect(preferences.strings(forKey: target.pinKey) == ["chat-3"])
  #expect(preferences.strings(forKey: legacy.pinKey) == ["stale-pin"])
}

@Test @MainActor
func firstKnownGatewayIDOnConnectLinkedMigratesLegacyBucketIntoViewModel() async {
  let preferences = InMemoryChatPreferences()
  let legacy = GatewayPreferenceScope.legacy(address: "", instance: "phone")
  preferences.save(["chat-a"], forKey: legacy.pinKey)
  preferences.save(["chat-b"], forKey: legacy.mutedKey)

  let mac = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "nk-a", address: "", receiver: "r-a",
    linkedAtMs: 1, relay: "relay.nessa.dev:443", nativeKey: "nk-a")
  let store = MessagesViewModel(
    service: MessagingService(repository: PreferenceScopeRepository(gatewayID: "gw-studio")),
    credentials: InMemoryCredentialStore(),
    preferences: preferences)

  await store.connectLinked(mac, instance: "phone", products: PreferenceScopeOpener())

  #expect(store.pinnedChats == ["chat-a"])
  #expect(store.mutedChats == ["chat-b"])
  #expect(preferences.strings(forKey: legacy.pinKey) == nil)
  #expect(preferences.strings(forKey: GatewayPreferenceScope.gateway("gw-studio").pinKey) == ["chat-a"])
}

@Test @MainActor
func organizationScopeStaysStableAcrossOfflineAndReconnect() async {
  let preferences = InMemoryChatPreferences()
  let repository = PreferenceScopeRepository(gatewayID: "gw-org")
  let hosted = PreferenceScopeHostedOpener()
  let org = HostedOrganization(origin: "https://org.example.com")
  let expectedScope = GatewayPreferenceScope.legacy(address: org.origin, instance: "phone")

  let store = MessagesViewModel(
    service: MessagingService(repository: repository),
    credentials: InMemoryCredentialStore(),
    preferences: preferences)

  await store.connectHosted(org, instance: "phone", products: hosted)
  #expect(store.connected)
  #expect(store.currentPreferenceScope == expectedScope)

  store.togglePin("chat-a")
  store.markUnread("chat-b")
  store.toggleAlerts("chat-a")
  #expect(store.pinnedChats == ["chat-a"])
  #expect(store.unreadChats == ["chat-b"])
  #expect(store.mutedChats == ["chat-a"])
  // Must not migrate to gw: bucket for organizations.
  #expect(
    preferences.strings(forKey: GatewayPreferenceScope.migrationMarkerKey(forGatewayID: "gw-org"))
      == nil)
  #expect(preferences.strings(forKey: GatewayPreferenceScope.gateway("gw-org").pinKey) == nil)

  // Disconnect, go offline, and reconnect: preferences must stay visible and editable.
  await store.manualDisconnect()
  await repository.setOffline(true)
  await store.connectHosted(org, instance: "phone", products: hosted)
  #expect(!store.connected)
  #expect(store.currentPreferenceScope == expectedScope)
  #expect(store.pinnedChats == ["chat-a"])
  #expect(store.unreadChats == ["chat-b"])
  #expect(store.mutedChats == ["chat-a"])

  // Toggle while offline.
  store.togglePin("chat-b")
  #expect(store.pinnedChats == ["chat-a", "chat-b"])

  // Come back online and reconnect: both online and offline toggles persist.
  await repository.setOffline(false)
  await store.connectHosted(org, instance: "phone", products: hosted)
  #expect(store.connected)
  #expect(store.currentPreferenceScope == expectedScope)
  #expect(store.pinnedChats == ["chat-a", "chat-b"])
  #expect(store.unreadChats == ["chat-b"])
  #expect(store.mutedChats == ["chat-a"])
}

@Test @MainActor
func reconnectAfterBindUsesGatewayScopeFromFirstLoadWithoutFlicker() async {
  let preferences = InMemoryChatPreferences()
  let repository = PreferenceScopeRepository(gatewayID: "gw-studio")
  let opener = PreferenceScopeOpener()
  let mac = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "nk-a", address: "", receiver: "r-a",
    linkedAtMs: 1, relay: "relay.nessa.dev:443", nativeKey: "nk-a")

  let store = MessagesViewModel(
    service: MessagingService(repository: repository),
    credentials: InMemoryCredentialStore(),
    preferences: preferences)

  await store.enter(
    .desktop(mac), address: "", instance: "phone", hosted: nil, linked: opener, explicit: true)
  await store.settled()
  #expect(store.connected)
  #expect(store.currentPreferenceScope == .gateway("gw-studio"))

  store.togglePin("chat-a")
  #expect(store.pinnedChats == ["chat-a"])

  // Disconnect, go offline, then reconnectLinked (goes through offer.way).
  // Even though dial fails before handshake, gw: scope must be active from the start.
  await store.manualDisconnect()
  await repository.setOffline(true)
  await store.reconnectLinked()
  await store.settled()

  #expect(!store.connected)
  #expect(store.currentPreferenceScope == .gateway("gw-studio"))
  #expect(store.pinnedChats == ["chat-a"])

  // Toggle while offline in reconnect window: must persist when back online.
  store.togglePin("chat-b")
  await repository.setOffline(false)
  await store.reconnectLinked()
  await store.settled()
  #expect(store.connected)
  #expect(store.currentPreferenceScope == .gateway("gw-studio"))
  #expect(store.pinnedChats == ["chat-a", "chat-b"])
}

@Test @MainActor
func togglesBeforeFirstHandshakePersistAfterGatewayIDIsLearned() async {
  let preferences = InMemoryChatPreferences()
  let repository = PreferenceScopeRepository(gatewayID: "gw-studio", offline: true)
  let opener = PreferenceScopeOpener()
  let mac = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "nk-a", address: "", receiver: "r-a",
    linkedAtMs: 1, relay: "relay.nessa.dev:443", nativeKey: "nk-a")

  let store = MessagesViewModel(
    service: MessagingService(repository: repository),
    credentials: InMemoryCredentialStore(),
    preferences: preferences)

  // First connect fails offline before gatewayID is ever known.
  await store.connectLinked(mac, instance: "phone", products: opener)
  #expect(!store.connected)
  #expect(store.currentPreferenceScope == .linkedDesktop(mac.id))

  // Toggle before handshake.
  store.togglePin("chat-a")
  store.markUnread("chat-b")
  store.toggleAlerts("chat-a")
  #expect(store.pinnedChats == ["chat-a"])

  // Come online and complete handshake: pre-handshake toggles must survive into gw: scope.
  await repository.setOffline(false)
  await store.connectLinked(mac, instance: "phone", products: opener)
  #expect(store.connected)
  #expect(store.currentPreferenceScope == .gateway("gw-studio"))
  #expect(store.pinnedChats == ["chat-a"])
  #expect(store.unreadChats == ["chat-b"])
  #expect(store.mutedChats == ["chat-a"])
}

@Test @MainActor
func twoRecordsReportingSameGatewayIDShareOneBucket() async {
  let preferences = InMemoryChatPreferences()
  let opener = PreferenceScopeOpener()

  let recordA = LinkedDesktop(
    id: UUID(), name: "Studio (old pairing)", gateway: "nk-1", address: "", receiver: "r-1",
    linkedAtMs: 1, relay: "relay.nessa.dev:443", nativeKey: "nk-1")
  let recordB = LinkedDesktop(
    id: UUID(), name: "Studio (re-paired)", gateway: "nk-2", address: "", receiver: "r-2",
    linkedAtMs: 2, relay: "relay.nessa.dev:443", nativeKey: "nk-2")

  let storeA = MessagesViewModel(
    service: MessagingService(repository: PreferenceScopeRepository(gatewayID: "gw-shared")),
    credentials: InMemoryCredentialStore(),
    preferences: preferences)
  await storeA.connectLinked(recordA, instance: "phone", products: opener)
  storeA.togglePin("chat-a")
  storeA.toggleAlerts("chat-b")

  let storeB = MessagesViewModel(
    service: MessagingService(repository: PreferenceScopeRepository(gatewayID: "gw-shared")),
    credentials: InMemoryCredentialStore(),
    preferences: preferences)
  await storeB.connectLinked(recordB, instance: "phone", products: opener)
  #expect(storeB.currentPreferenceScope == .gateway("gw-shared"))
  #expect(storeB.pinnedChats == ["chat-a"])
  #expect(storeB.mutedChats == ["chat-b"])
}

@Test @MainActor
func learnIdentityEndToEndWithViewModelPersistsAndReusesGatewayScope() async throws {
  let preferences = InMemoryChatPreferences()
  let mac = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "nk-e2e", address: "", receiver: "r-e2e",
    linkedAtMs: 1, relay: "relay.nessa.dev:443", nativeKey: "nk-e2e")
  let desktopStore = PreferenceScopeDesktopStore(mac)
  let linking = DesktopLinking(
    finder: UnusedGatewayFinder(),
    store: desktopStore,
    locations: UnusedDesktopLocations(),
    sessions: UnusedSessionFactory())

  let readyJSON = Data(
    """
    {
      "version": 1,
      "complete": true,
      "buildVersion": "1.0.0",
      "gatewayId": "gw-e2e",
      "principalId": "owner",
      "organizationId": "org",
      "membershipId": "m",
      "credentialId": "c",
      "audienceId": "a",
      "expiresAtSeconds": null,
      "grants": [],
      "methods": []
    }
    """.utf8)
  let nativeOpener = PreferenceScopeOpener(readyData: readyJSON)
  let products = LinkedDesktopProducts(linking: linking, native: nativeOpener)
  let repository = PreferenceScopeRepository(gatewayID: "gw-e2e", callExchangeReady: true)

  let store = MessagesViewModel(
    service: MessagingService(repository: repository),
    credentials: InMemoryCredentialStore(),
    preferences: preferences)

  await store.connectLinked(mac, instance: "phone", products: products)
  #expect(store.connected)
  #expect(store.currentPreferenceScope == .gateway("gw-e2e"))
  #expect(try await desktopStore.load().first?.gatewayID == "gw-e2e")

  store.togglePin("chat-a")

  // A fresh ViewModel given the stale record (gatewayID == nil) while offline
  // re-reads the store and starts directly on gw:gw-e2e.
  await repository.setOffline(true)
  let relaunched = MessagesViewModel(
    service: MessagingService(repository: repository),
    credentials: InMemoryCredentialStore(),
    preferences: preferences)
  await relaunched.connectLinked(mac, instance: "phone", products: products)
  #expect(!relaunched.connected)
  #expect(relaunched.currentPreferenceScope == .gateway("gw-e2e"))
  #expect(relaunched.pinnedChats == ["chat-a"])
}

@Test @MainActor
func noExtraReconnectAfterBindWhenEnteringUpdatedRecord() async {
  let preferences = InMemoryChatPreferences()
  let repository = PreferenceScopeRepository(gatewayID: "gw-studio")
  let opener = PreferenceScopeOpener()
  let mac = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "nk-a", address: "", receiver: "r-a",
    linkedAtMs: 1, relay: "relay.nessa.dev:443", nativeKey: "nk-a")

  let store = MessagesViewModel(
    service: MessagingService(repository: repository),
    credentials: InMemoryCredentialStore(),
    preferences: preferences)

  await store.enter(
    .desktop(mac), address: "", instance: "phone", hosted: nil, linked: opener, explicit: true)
  await store.settled()
  #expect(store.connected)
  #expect(await opener.openCount == 1)
  #expect(await repository.connectLinkedCount == 1)

  // Re-entering the same Mac after its stored record learned gatewayID must not drop+reconnect.
  await store.enter(
    .desktop(mac.binding(gatewayID: "gw-studio")), address: "", instance: "phone",
    hosted: nil, linked: opener, explicit: false)
  await store.settled()
  #expect(store.connected)
  #expect(await opener.openCount == 1)
  #expect(await repository.connectLinkedCount == 1)
}

@Test @MainActor
func migrationDoesNotDeleteLegacyKeysUsedBySavedPlainAddressConnection() async {
  let preferences = InMemoryChatPreferences()
  let address = "192.168.1.20:47650"
  let instance = "phone"
  let legacy = GatewayPreferenceScope.legacy(address: address, instance: instance)
  preferences.save(["address": address, "instance": instance], forKey: "nessa.connection.saved")
  preferences.save(["chat-a"], forKey: legacy.pinKey)
  preferences.save(["chat-b"], forKey: legacy.mutedKey)

  let mac = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "aud-1", address: address, receiver: "r-a",
    linkedAtMs: 1, audience: "aud-1")
  let store = MessagesViewModel(
    service: MessagingService(repository: PreferenceScopeRepository(gatewayID: "gw-lan")),
    credentials: InMemoryCredentialStore(),
    preferences: preferences)

  await store.connectLinked(mac, instance: instance, products: PreferenceScopeOpener())

  #expect(store.pinnedChats == ["chat-a"])
  #expect(store.mutedChats == ["chat-b"])
  #expect(preferences.strings(forKey: GatewayPreferenceScope.gateway("gw-lan").pinKey) == ["chat-a"])
  // Legacy bucket must be preserved (copy-only) because a saved plain-address profile uses it.
  #expect(preferences.strings(forKey: legacy.pinKey) == ["chat-a"])
  #expect(preferences.strings(forKey: legacy.mutedKey) == ["chat-b"])
}

private actor HeldStoredDesktopOpener: LinkedProductOpening {
  private(set) var openCount = 0
  private var held: CheckedContinuation<Void, Never>?
  private var reached: CheckedContinuation<Void, Never>?
  private var didReach = false
  func open(_ desktop: LinkedDesktop, instance: String) async throws -> any GatewayProductExchange {
    openCount += 1
    return PreferenceScopeExchange()
  }
  func storedDesktop(id: UUID) async -> LinkedDesktop? {
    didReach = true
    reached?.resume()
    reached = nil
    await withCheckedContinuation { held = $0 }
    return nil
  }
  func waitUntilReached() async {
    if didReach { return }
    await withCheckedContinuation { reached = $0 }
  }
  func release() {
    held?.resume()
    held = nil
  }
}

@Test @MainActor
func forgettingTheMacWhileItsRecordIsReadStopsTheConnect() async {
  let repository = PreferenceScopeRepository(gatewayID: "gw-studio")
  let opener = HeldStoredDesktopOpener()
  let mac = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "nk-a", address: "", receiver: "r-a",
    linkedAtMs: 1, relay: "relay.nessa.dev:443", nativeKey: "nk-a")
  let store = MessagesViewModel(
    service: MessagingService(repository: repository),
    credentials: InMemoryCredentialStore(),
    preferences: InMemoryChatPreferences())

  await store.enter(
    .desktop(mac), address: "", instance: "phone", hosted: nil, linked: opener, explicit: true)
  await opener.waitUntilReached()
  let forgetting = Task { @MainActor in
    await store.forget(.desktop(mac)) {}
  }
  await forgetting.value
  await opener.release()
  await store.settled()

  #expect(!store.connected)
  #expect(await opener.openCount == 0)
  #expect(await repository.connectLinkedCount == 0)
}
