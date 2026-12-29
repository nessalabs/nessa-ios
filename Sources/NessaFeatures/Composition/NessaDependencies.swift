import Foundation

/// The only production wiring point: UI and application code never construct adapters.
@MainActor public struct NessaDependencies {
  public enum Mode { case live, development }
  public let mode: Mode
  public let service: MessagingService
  public let credentials: any NessaCredentialStoring
  public let preferences: any ChatPreferences
  public let retainedSessions: (any RetainedSessionFactory)?
  public let phoneSync: (any PhoneSyncRunning)?
  public let conversationSharing: PhoneConversationSharing?
  public let conversationDeletion: PhoneConversationDeletion?
  public let phoneChat: PhoneProductChat?
  /// Pairing with a desktop by its code; live builds only.
  public let desktopLinking: DesktopLinking?
  /// The paired desktop's product session over its native link.
  let linkedProducts: (any LinkedProductOpening)?
  /// Signing in to an organization's hosted gateway; live builds only.
  public let organizationSignIn: OrganizationSignIn?
  /// The organization's product session over its hosted gateway.
  let hostedProducts: (any HostedProductOpening)?
  /// The person's Nessa account, for finding their Macs; live builds only.
  let nessaCloud: (any NessaCloudAccountPort)?
  /// The connected gateway's tasks; nil where the repository keeps none.
  public let tasks: TasksService?
  private let snapshots: PhoneSnapshotSession
  private let recovery: ConnectionRecovery
  private let speechFactory: @MainActor () -> any SpeechTranscribing
  private let phoneOutboxRoot: URL?
  private let shareIntents: (any PhoneConversationShareIntentStoring)?
  private let injectedPhoneSync: (any PhoneSyncRunning)?
  private let injectedTaskGateway: (any NessaTaskGateway)?
  /// Sample work for development builds, one copy for the run so what is done stays done.
  private let sampleWork: ProjectWork?
  private let gatewayRepositoryFactory: (@MainActor (GatewaySource) -> any MessagingRepository)?
  let launchConnection: (address: String, credential: String)?
  private var alerts: any AlertPosting
  private var background: any BackgroundHolding
  private var workCard: any WorkCardShowing
  public init(
    mode: Mode, repository: any MessagingRepository, directory: (any AgentDirectory)? = nil,
    credentials: any NessaCredentialStoring, preferences: any ChatPreferences,
    launchConnection: (address: String, credential: String)? = nil,
    speechFactory: (@MainActor () -> any SpeechTranscribing)? = nil,
    snapshots: PhoneSnapshotSession? = nil, recovery: ConnectionRecovery? = nil,
    retainedSessions: (any RetainedSessionFactory)? = nil,
    nessaCloud: (any NessaCloudAccountPort)? = nil,
    phoneSync: (any PhoneSyncRunning)? = nil,
    shareIntents: (any PhoneConversationShareIntentStoring)? = nil,
    deletionIntents: (any PhoneDeletionIntentStoring)? = nil,
    phoneOutboxRoot: URL? = nil,
    taskGateway: (any NessaTaskGateway)? = nil,
    gatewayRepositoryFactory: (@MainActor (GatewaySource) -> any MessagingRepository)? = nil
  ) {
    self.mode = mode
    self.alerts = SilentAlerts()
    self.background = NoBackgroundTime()
    self.workCard = NoWorkCard()
    self.sampleWork = mode == .development ? .sample() : nil
    self.phoneOutboxRoot = phoneOutboxRoot
    self.shareIntents = shareIntents
    self.injectedPhoneSync = phoneSync
    self.injectedTaskGateway = taskGateway
    self.gatewayRepositoryFactory = gatewayRepositoryFactory
    self.service = MessagingService(
      repository: repository, directory: directory ?? (repository as? any AgentDirectory))
    self.credentials = credentials
    self.preferences = preferences
    self.retainedSessions = retainedSessions
    let snapshotOwner =
      snapshots
      ?? PhoneSnapshotSession(
        store: mode == .live ? PhoneSnapshotStore() : InMemoryPhoneSnapshotStore())
    self.snapshots = snapshotOwner
    if let phoneSync {
      self.phoneSync = phoneSync
    } else if mode == .live, let retainedSessions,
      let identity = repository as? any AuthenticatedGatewaySessionProviding,
      let pairing = repository as? any GatewayPairingManaging
    {
      let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Nessa/PhoneProfiles", isDirectory: true)
      let profiles = PhoneProfileStore(root: root)
      let profileCredentials = PhoneProfileCredentials()
      let locations = PhoneNativeLocations(root: root)
      self.phoneSync = PhoneSyncRuntime(
        profiles: profiles, credentials: profileCredentials,
        factory: {
          PhoneProfileCoordinator(
            profiles: profiles, credentials: profileCredentials, locations: locations,
            identity: identity, pairing: pairing, factory: retainedSessions,
            withdrawal: snapshotOwner)
        })
    } else {
      self.phoneSync = nil
    }
    if let sync = self.phoneSync, repository is any GatewayConversationSharingProviding {
      let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Nessa/PhoneProfiles", isDirectory: true)
      self.conversationSharing = PhoneConversationSharing(
        product: self.service, sync: sync,
        store: shareIntents ?? PhoneConversationShareIntentStore(root: root))
    } else {
      self.conversationSharing = nil
    }
    if mode == .live, repository is any GatewayConversationDeleting {
      let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Nessa/PhoneProfiles", isDirectory: true)
      self.conversationDeletion = PhoneConversationDeletion(
        product: self.service, store: deletionIntents ?? PhoneDeletionIntentStore(root: root))
    } else {
      self.conversationDeletion = nil
    }
    self.recovery = recovery ?? ConnectionRecovery(waiting: SystemRecoveryWait())
    if mode == .live, let transport = repository as? any PhoneProductTransportFactory {
      let directory =
        phoneOutboxRoot
        ?? FileManager.default.urls(
          for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Nessa/PhoneOutbox", isDirectory: true)
      phoneChat = PhoneProductChat(root: directory, transport: transport)
    } else {
      phoneChat = nil
    }
    // Introductions open native sessions, so the account needs pairing's native side.
    self.nessaCloud =
      nessaCloud ?? (mode == .live && retainedSessions is NativeRetainedSessionFactory
        ? NativeNessaCloudAccount() : nil)
    if mode == .live, let retainedSessions {
      let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Nessa/LinkedDesktops", isDirectory: true)
      let locations = LinkedDesktopLocations(root: root)
      let linking = DesktopLinking(
        finder: BonjourGatewayFinder(), store: LinkedDesktopsFileStore(root: root),
        locations: locations, sessions: retainedSessions)
      desktopLinking = linking
      linkedProducts = LinkedDesktopProducts(
        linking: linking, native: NativeLinkedProducts(locations: locations, cloud: self.nessaCloud))
    } else {
      desktopLinking = nil
      linkedProducts = nil
    }
    if mode == .live {
      let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Nessa/Organization", isDirectory: true)
      let native = NativeHostedOrganizations()
      organizationSignIn = OrganizationSignIn(
        store: HostedOrganizationFileStore(root: root), signing: native)
      hostedProducts = native
    } else {
      organizationSignIn = nil
      hostedProducts = nil
    }
    self.tasks = (taskGateway ?? repository as? any NessaTaskGateway).map {
      TasksService(gateway: $0)
    }
    self.launchConnection = launchConnection
    self.speechFactory =
      speechFactory ?? {
        if mode == .development { return MockSpeechTranscriber() }
        return AppleSpeechTranscriber()
      }
  }
  public static func live() -> Self {
    Self(
      mode: .live, repository: liveRepository(), credentials: NessaCredentialStore(),
      preferences: UserDefaultsChatPreferences(), retainedSessions: NativeRetainedSessionFactory())
  }
  public static func development(repository: any MessagingRepository = MockRepository()) -> Self {
    Self(
      mode: .development, repository: repository, credentials: InMemoryCredentialStore(),
      preferences: InMemoryChatPreferences(), nessaCloud: MockNessaCloudAccount(),
      taskGateway: MockTaskGateway())
  }
  /// Debug builds run against mocks unless told to run live: by `NESSA_MODE=live` in the launch
  /// environment (Xcode schemes, UI tests), or by the bundle's `NessaMode` entry, which
  /// `iphone.sh` sets so an app opened from the phone's home screen talks to real Macs.
  public static func configured(
    environment: [String: String] = ProcessInfo.processInfo.environment,
    bundleMode: String? = Bundle.main.object(forInfoDictionaryKey: "NessaMode") as? String
  ) -> Self {
    #if DEBUG
      if (environment["NESSA_MODE"] ?? bundleMode) == "live" {
        let launchConnection: (address: String, credential: String)?
        if let address = environment["NESSA_TEST_GATEWAY_URL"],
          let credential = environment["NESSA_TEST_CREDENTIAL"], !credential.isEmpty
        {
          launchConnection = (address, credential)
        } else {
          launchConnection = nil
        }
        return Self(
          mode: .live, repository: liveRepository(),
          credentials: NessaCredentialStore(), preferences: UserDefaultsChatPreferences(),
          launchConnection: launchConnection, retainedSessions: NativeRetainedSessionFactory(),
          // The `nessa-cloud.json` of a Nessa Cloud other than the released one.
          nessaCloud: environment["NESSA_TEST_CLOUD"].map {
            NativeNessaCloudAccount(configJson: $0)
          }
        ).alertingOnPhone()
      }
      return .development(repository: MockRepository(agents: SampleWorkStarting.agents, richDecisions: true))
        .alertingOnPhone()
    #else
      return .live().alertingOnPhone()
    #endif
  }
  public func makeMessagesViewModel() -> MessagesViewModel {
    MessagesViewModel(
      service: service, credentials: credentials, preferences: preferences,
      snapshots: snapshots, recovery: recovery, phoneSync: phoneSync,
      conversationSharing: conversationSharing, phoneChat: phoneChat)
  }

  /// Builds an isolated per-gateway `MessagesViewModel` with its own client,
  /// service, snapshot session, phone sync, and product chat outbox. Disk roots
  /// remain shared because files are keyed by `PhoneCacheScope.key`.
  public func makeGatewayStore(
    for source: GatewaySource,
    admit: (@Sendable (String) async -> Bool)? = nil,
    onRetire: (@Sendable () async -> Void)? = nil
  ) -> MessagesViewModel {
    let isAddressSource: Bool
    if case .address = source {
      isAddressSource = true
    } else {
      isAddressSource = false
    }

    let outboxDirectory =
      phoneOutboxRoot
      ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Nessa/PhoneOutbox", isDirectory: true)

    let gatewayRepository: any MessagingRepository
    let gatewaySnapshots: PhoneSnapshotSession
    let gatewayPhoneChat: PhoneProductChat?

    if let gatewayRepositoryFactory {
      gatewayRepository = gatewayRepositoryFactory(source)
      gatewaySnapshots = PhoneSnapshotSession(
        store: mode == .live ? PhoneSnapshotStore() : InMemoryPhoneSnapshotStore())
      gatewayPhoneChat = (gatewayRepository as? any PhoneProductTransportFactory).map {
        PhoneProductChat(root: outboxDirectory, transport: $0)
      }
    } else if mode == .live {
      let client = Self.liveRepository()
      gatewayRepository = client
      gatewaySnapshots = PhoneSnapshotSession(store: PhoneSnapshotStore())
      gatewayPhoneChat = PhoneProductChat(root: outboxDirectory, transport: client)
    } else {
      gatewayRepository = isAddressSource ? service.repository : MockRepository()
      gatewaySnapshots = PhoneSnapshotSession(store: InMemoryPhoneSnapshotStore())
      gatewayPhoneChat = nil
    }

    let gatewayService = MessagingService(
      repository: gatewayRepository,
      directory: gatewayRepository as? any AgentDirectory)

    let gatewayPhoneSync: (any PhoneSyncRunning)?
    if let injectedPhoneSync {
      gatewayPhoneSync = injectedPhoneSync
    } else if mode == .live, let retainedSessions,
      let identity = gatewayRepository as? any AuthenticatedGatewaySessionProviding,
      let pairing = gatewayRepository as? any GatewayPairingManaging
    {
      let root = FileManager.default.urls(
        for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Nessa/PhoneProfiles", isDirectory: true)
      let profiles = PhoneProfileStore(root: root)
      let profileCredentials = PhoneProfileCredentials()
      let locations = PhoneNativeLocations(root: root)
      gatewayPhoneSync = PhoneSyncRuntime(
        profiles: profiles, credentials: profileCredentials,
        factory: {
          PhoneProfileCoordinator(
            profiles: profiles, credentials: profileCredentials, locations: locations,
            identity: identity, pairing: pairing, factory: retainedSessions,
            withdrawal: gatewaySnapshots)
        })
    } else {
      gatewayPhoneSync = nil
    }

    let gatewayConversationSharing: PhoneConversationSharing?
    if let sync = gatewayPhoneSync,
      gatewayRepository is any GatewayConversationSharingProviding
    {
      let root = FileManager.default.urls(
        for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Nessa/PhoneProfiles", isDirectory: true)
      gatewayConversationSharing = PhoneConversationSharing(
        product: gatewayService, sync: sync,
        store: shareIntents ?? PhoneConversationShareIntentStore(root: root))
    } else {
      gatewayConversationSharing = nil
    }

    return MessagesViewModel(
      service: gatewayService, credentials: credentials, preferences: preferences,
      snapshots: gatewaySnapshots, recovery: recovery, phoneSync: gatewayPhoneSync,
      conversationSharing: gatewayConversationSharing, phoneChat: gatewayPhoneChat,
      admit: admit, onConnectionRetired: onRetire)
  }

  /// What `store`'s computer offers around its chats.
  func work(for store: MessagesViewModel) -> ProjectWork {
    sampleWork ?? (store.service.repository as? NessaGatewayClient)?.work ?? ProjectWork()
  }

  func makeWorkAlerts(for gateways: GatewaysViewModel) -> WorkAlertsModel {
    WorkAlertsModel(
      gateways: gateways, alerts: alerts, background: background,
      card: WorkCardModel(showing: workCard, changes: { [self] in work(for: $0).changes }),
      preferences: preferences,
      handoffPort: { [self] in work(for: $0).handoffs },
      remotePort: { [self] in work(for: $0).phoneAlerts })
  }

  /// The same with the phone's own alerts, which only a running app may use.
  private func alertingOnPhone() -> Self {
    var copy = self
    #if os(iOS)
      copy.alerts = SystemAlerts()
      copy.background = SystemBackgroundTime()
      copy.workCard = SystemWorkCard()
    #endif
    return copy
  }

  public func makeTasksViewModel(for store: MessagesViewModel) -> TasksViewModel {
    let gateway = injectedTaskGateway ?? (store.service.repository as? any NessaTaskGateway)
    return TasksViewModel(service: gateway.map { TasksService(gateway: $0) })
  }

  public func makeGatewaysViewModel() -> GatewaysViewModel {
    let registry = GatewayRegistry()
    return GatewaysViewModel(
      registry: registry,
      linkedProducts: linkedProducts,
      hostedProducts: hostedProducts,
      preferences: preferences,
      storeFactory: { source, admit, onRetire in
        self.makeGatewayStore(for: source, admit: admit, onRetire: onRetire)
      },
      tasksFactory: { store in
        self.makeTasksViewModel(for: store)
      })
  }
  private static func liveRepository() -> NessaGatewayClient {
    NessaGatewayClient(journal: PhoneCommandJournal(store: PhoneCommandStore()))
  }
  public func makeDesktopLinkViewModel() -> DesktopLinkViewModel {
    DesktopLinkViewModel(
      linking: desktopLinking,
      linkedDesktops: mode == .development ? MockNessaCloudAccount.pairedMacs : [],
      preferences: preferences)
  }
  public func makeNessaCloudViewModel(link: DesktopLinkViewModel) -> NessaCloudViewModel {
    NessaCloudViewModel(cloud: nessaCloud, link: link, deviceName: PhoneDeviceName.current())
  }
  public func makeOrganizationSignInViewModel() -> OrganizationSignInViewModel {
    OrganizationSignInViewModel(signIn: organizationSignIn)
  }
  public func makeTasksViewModel() -> TasksViewModel {
    TasksViewModel(service: tasks)
  }
  public func makeDictationViewModel() -> DictationViewModel {
    DictationViewModel(transcriber: speechFactory())
  }
}
