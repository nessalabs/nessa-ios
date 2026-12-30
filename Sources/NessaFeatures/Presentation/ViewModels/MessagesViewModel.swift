import Observation
import Foundation

@MainActor
@Observable
public final class MessagesViewModel {
  public var conversations: [NessaConversation] = [] {
    didSet { waitsChanged() }
  }
  /// What the chats' rows say waits on the person, and the asks among it as reviews, by chat.
  public private(set) var listedWaits: [WaitingReviews.Review] = []
  private var asks: [String: NessaPermission] = [:]
  private func waitsChanged() {
    let waits = conversations.flatMap(\.waits)
    guard waits != listedWaits else { return }
    listedWaits = waits
    asks = conversations.reduce(into: [:]) { $0[$1.id] = $1.ask?.permission }
  }
  /// Everything known to wait, for what tells the person of it; nil until the connection said.
  var announcedWaits: [WaitingReviews.Review]? {
    let archived = Set(archivedChats)
    return waitingReviews.map {
      $0.reviews + listedWaits.filter { !archived.contains($0.conversationId) }
    }
  }
  /// What the chat's agent put to the person, as the card asks it.
  func ask(in id: String) -> NessaPermission? { asks[id] }
  /// Each chat's view as the gateway last gave it. What the reader sees is `shownView`.
  public private(set) var views: [String: NessaConversationView] = [:] {
    didSet { viewsChanged(from: oldValue) }
  }
  /// Each chat's scroll-back: the turns read before its view, and the read under way. Its own
  /// state machine owns what was read; a chat's entry is reset when its view is let go.
  private var paging: [String: EarlierPaging] = [:]
  /// When each chat's view last changed here, which moves a retry's due time onto this clock.
  @ObservationIgnored private var viewReceivedAt: [String: Date] = [:]
  private struct Shown {
    let view: NessaConversationView
    let fold: RetryFold
  }
  @ObservationIgnored private var shownCache: [String: Shown] = [:]
  public private(set) var reactions: [String: String] = [:]
  @ObservationIgnored private var reactionKey = ""
  public private(set) var replyTargets: [String: String] = [:]
  @ObservationIgnored private var replyKey = ""
  private struct ReplyProjection {
    let name: String
    let turns: [NessaTurn]
    let targets: [String: String]
    let value: ConversationReplies
  }
  @ObservationIgnored private var replyProjections: [String: ReplyProjection] = [:]
  @ObservationIgnored private var listVersion = 0
  @ObservationIgnored private var readVersions: [String: Int] = [:]
  @ObservationIgnored private var viewCursors: [String: ConversationCursor] = [:]
  @ObservationIgnored private var unlistedCreations: [String: NessaConversation] = [:]
  private var deletedIDs: Set<String> = []
  public private(set) var pendingDeletionIDs: Set<String> = []
  public var visibleConversations: [NessaConversation] {
    conversations.filter { !pendingDeletionIDs.contains($0.id) }
  }
  public func isDeleting(_ identifier: String) -> Bool {
    pendingDeletionIDs.contains(identifier)
      || agentThreads[identifier].map { pendingDeletionIDs.contains($0) } == true
  }
  public var connected = false {
    didSet {
      guard connected != oldValue else { return }
      reviewsRead = false
      if connected { linkWait.end() } else if foreground { linkWait.begin() }
    }
  }
  let linkWait = LinkWait()
  public var busy = false
  public var sending = false
  public var error: String?
  public var listComplete = true
  public var agentProfiles: [AgentProfile] = []
  /// The person's channels, the default one first. Empty from a gateway that lists none.
  public private(set) var channels: [NessaChannel] = []
  public var pinnedChats: [String] = []
  public var pinnedProjects: [String] = []
  public var unreadChats: [String] = []
  public var mutedChats: [String] = []
  /// The chats the gateway holds archived, read when Settings' Archived page is shown. The
  /// gateway decides which chats are archived; a new message there unarchives one, and the
  /// inbox feed (which lists only unarchived chats) showing it again takes it off this list.
  /// Their rows also stay in `conversations`, so opening and previewing work the same.
  public private(set) var archivedConversations: [NessaConversation] = []
  public var archivedChats: [String] { archivedConversations.map(\.id) }
  /// The reviews the connection last announced as waiting; nil before the first
  /// announcement and once the connection ends.
  public private(set) var waitingReviews: WaitingReviews?
  /// Whether this connection's first announcement came and its chats were read for it.
  private var reviewsRead = false
  /// Whether everything that waited when the connection was made is read, as far as it can be.
  /// A computer still out of reach after a moment is not waited for.
  var waitsAreRead: Bool { connected ? reviewsRead : linkWait.stage != .brief }
  /// The reviews `watchReviews` already read a chat for, each with the chat's last change.
  @ObservationIgnored private var reviewReadsTried: Set<String> = []
  /// Counts announcements, so reads one queued give way to a newer one.
  @ObservationIgnored private var reviewAnnouncements = 0
  /// The `watchReviews` run that owns the two above; an older one ending leaves them be.
  @ObservationIgnored private var reviewWatch = UUID()
  /// The chats grouped as the Agents view shows them, from the listed chats. A chat waits
  /// on the person when the gateway announces a review in it, so a chat never opened here
  /// still shows, or when a view read here holds one. The announcement alone is not the
  /// whole answer: the gateway names a bounded set and can drop older reviews that still
  /// wait. So both count, and a view holding a review the announcement leaves out is read
  /// again (`watchReviews`), which takes a review answered on another device away.
  public var agentsGlance: AgentsGlance {
    let archived = Set(archivedChats)
    let read = Set(views.filter { !$0.value.reviews.isEmpty }.keys)
    return AgentsGlance(
      conversations: visibleConversations.filter { !archived.contains($0.id) },
      waiting: read.union(waitingReviews?.conversationIDs ?? [])
        .union(listedWaits.map(\.conversationId)),
      unread: Set(unreadChats))
  }
  /// The review a chat's card asks about: the oldest one the gateway announced, when the
  /// view read here holds it, otherwise the oldest the view holds. Without any, what the agent
  /// put to the person.
  public func waitingPermission(in id: String) -> NessaPermission? {
    guard let permissions = views[id]?.permissions, !permissions.isEmpty else { return asks[id] }
    let announced = waitingReviews?.reviews.filter { $0.conversationId == id } ?? []
    for review in announced {
      if let permission = permissions.first(where: { review.matches($0) }) { return permission }
    }
    return permissions.first
  }
  /// Whether the chat's agent waits on the person, for an answer of any kind.
  public func waits(in id: String) -> Bool {
    waitingPermission(in: id) != nil || listedWaits.contains { $0.conversationId == id }
  }
  /// A project's threads: its chats without the coordinator chat the project opens at.
  public func threads(in channel: NessaChannel) -> [NessaConversation] {
    conversations(inChannel: channel.id).filter { $0.id != channel.coordinator }
  }
  /// The chats in a channel, newest first; a chat that names no channel is in none of them.
  public func conversations(inChannel id: String) -> [NessaConversation] {
    let archived = Set(archivedChats)
    return visibleConversations.filter {
      $0.channelId == id && !archived.contains($0.id)
    }
  }
  /// Chats that are in no project.
  var looseConversations: [NessaConversation] {
    let archived = Set(archivedChats)
    return visibleConversations.filter {
      ($0.channelId ?? NessaChannel.defaultID) == NessaChannel.defaultID && !archived.contains($0.id)
    }
  }
  public enum PreviewState: Equatable {
    case available(NessaConversationView)
    case loading, empty, unavailable
  }
  private var previewViews: [String: NessaConversationView] = [:]
  /// Each saved preview's chat time (`updatedAtMs`) as listed when it was read.
  @ObservationIgnored private var previewStamps: [String: Double] = [:]
  private struct PreviewRead: Sendable {
    let token: UUID
    let task: Task<Void, Never>
  }
  @ObservationIgnored private var previewReads: [String: PreviewRead] = [:]
  private var loadingPreviews: Set<String> = []
  @ObservationIgnored private var statusKey = ""
  let preferences: any ChatPreferences
  /// What the person has typed on this computer and not sent, by chat.
  @ObservationIgnored let drafts: DraftShelf
  @ObservationIgnored let startHabits: WorkStartHabits
  private var conversationAgents: [String: String] = [:]
  @ObservationIgnored private var identityKey = ""
  private var agentThreads: [String: String] = [:]
  @ObservationIgnored private var pinKey = ""
  @ObservationIgnored private var pinnedProjectsKey = ""
  @ObservationIgnored private var threadKey = ""
  @ObservationIgnored private(set) var currentPreferenceScope: GatewayPreferenceScope?
  let service: MessagingService
  private let credentials: any NessaCredentialStoring
  @ObservationIgnored private var generation = 0
  /// The connection on which archived chats were read for words that name one.
  @ObservationIgnored private var soughtNamedChats: Int?
  public private(set) var connectionRevision = 0
  public private(set) var reconnecting = false
  public private(set) var deliveryScopeRevision = 0
  public private(set) var pendingCommands: [PreparedConversationCommand] = []
  public private(set) var pendingLoadError: String?
  public private(set) var acknowledgedCommands: Set<String> = []
  @ObservationIgnored private var acknowledgmentOrder: [String] = []
  public private(set) var checkingCommands: Set<String> = []
  @ObservationIgnored private var commandActions: [String: UUID] = [:]
  @ObservationIgnored private var pendingVersion = 0
  public var pendingCreations: [PreparedConversationCommand] {
    pendingCommands.filter { if case .create = $0 { true } else { false } }
  }
  public func pendingSubmissions(in id: String) -> [PreparedConversationCommand] {
    pendingCommands.filter { if case .submit = $0 { $0.conversationID == id } else { false } }
  }
  public func canSubmit(in id: String) -> Bool {
    connected && conversationAuthorityReady && !accessRevoked
      && (phoneChat != nil || !unavailableNativeIDs.contains(id))
      && pendingLoadError == nil && pendingSubmissions(in: id).isEmpty
  }
  /// A message sent to the chat now joins the turn that is running.
  func takesJoining(_ id: String) -> Bool { views[id]?.takesJoining ?? false }
  public func phoneDeliveries(in id: String) -> [PhoneOutboxView] {
    phoneDeliveries.filter {
      $0.conversationID == id && !($0.outcome == .draft || $0.outcome.claimsSubmission)
    }
  }
  public func submissionUnavailableReason(in id: String) -> String? {
    if accessRevoked { return "This phone’s access was revoked." }
    if !connected { return linkWait.stage == .brief ? nil : "Connect to send messages." }
    if phoneSetupBusy { return "Updating connection…" }
    if phoneChat == nil && unavailableNativeIDs.contains(id) {
      return "This chat isn’t available on this phone."
    }
    if phoneChat == nil && nativeConfigured && !nativeCommandReady {
      return phoneSyncError ?? "Chat connection is unavailable."
    }
    return nil
  }
  let snapshots: PhoneSnapshotSession?
  @ObservationIgnored private var snapshotLease: PhoneSnapshotSession.Lease?
  private let recovery: ConnectionRecovery?
  @ObservationIgnored private var recoveryTask: Task<Void, Never>?
  @ObservationIgnored private var retirementTask: Task<Void, Never>?
  @ObservationIgnored private var manualAttempt: Int?
  @ObservationIgnored private var foreground = true
  public private(set) var automaticConnectionEnabled = true
  private var originalConnection: Profile?
  @ObservationIgnored private var deletionDrains: [UUID: Task<Void, Never>] = [:]
  private static let automaticConnectionKey = "nessa.connection.automatic"
  private static let savedConnectionKey = "nessa.connection.saved"
  private struct Profile: Equatable, Sendable {
    let address: String
    let credential: String
    let instance: String
    /// The paired Mac or the organization this profile reaches through a
    /// product exchange, with no credential of its own; `nil` for a gateway
    /// address.
    var linked: LinkedRoute? = nil
    static func == (lhs: Self, rhs: Self) -> Bool {
      lhs.address.utf8.elementsEqual(rhs.address.utf8)
        && lhs.credential.utf8.elementsEqual(rhs.credential.utf8)
        && lhs.instance.utf8.elementsEqual(rhs.instance.utf8)
        && lhs.linked == rhs.linked
    }
  }
  /// What a profile's product session opens through instead of a gateway
  /// address: a paired Mac's native link, or an organization's hosted gateway.
  enum LinkedRoute: Equatable, Sendable {
    case desktop(UUID)
    case organization(String)
  }
  private var profile: Profile?
  /// The paired Mac the product session goes to, and how to open it; set by
  /// `connectLinked` and read again by every reconnect.
  private var linkedDesktop: LinkedDesktop?
  @ObservationIgnored private var linkedProducts: (any LinkedProductOpening)?
  /// The organization the product session goes to, and how to open it; set
  /// by `connectHosted` and read again by every reconnect.
  private var hostedOrganization: HostedOrganization?
  @ObservationIgnored private var hostedProducts: (any HostedProductOpening)?
  /// The route the session is on or moving to, and the routes being
  /// forgotten; only `RouteMachine.reduce` changes it.
  private(set) var routeState = RouteState()
  var takenWay: WayIn? { routeState.taken }
  /// A sign-out or a Mac being forgotten is under way.
  public var forgetting: Bool { !routeState.leaving.isEmpty }
  /// The way in the phone keeps, as the view last offered it, and how to open it.
  private struct Offer {
    let way: WayIn
    let address: String
    let instance: String
    let hosted: (any HostedProductOpening)?
    let linked: (any LinkedProductOpening)?
    let explicit: Bool
  }
  @ObservationIgnored private var offer: Offer?
  public private(set) var offeredWay: WayIn?
  /// The route events, run one after another.
  @ObservationIgnored private var routeOps: Task<Void, Never>?
  /// The connect the last route event started, and its route.
  @ObservationIgnored private var connecting: Task<Void, Never>?
  @ObservationIgnored private var connectingWay: WayIn?
  /// Which connect `connectingWay` belongs to, so an older one ending never
  /// clears the mark of a newer connect to the same route.
  @ObservationIgnored private var connectAttempt = 0
  /// The paired Mac this connection reaches, if it is a linked one.
  public var linkedDesktopID: UUID? {
    if case .desktop(let id) = profile?.linked { return id }
    return nil
  }
  /// The organization this connection reaches, if it is a hosted one.
  public var hostedOrigin: String? {
    if case .organization(let origin) = profile?.linked { return origin }
    return nil
  }
  private let phoneSync: (any PhoneSyncRunning)?
  let phoneChat: PhoneProductChat?
  private let conversationSharing: PhoneConversationSharing?
  private let admit: (@Sendable (String) async -> Bool)?
  private let onConnectionRetired: (@Sendable () async -> Void)?
  /// When true, this store is a non-current entry managed by `GatewayRegistry`
  /// and `GatewayEntryMachine`: local `ConnectionRecovery` is suppressed and
  /// mid-session drops are reported via `onManagedConnectionLost`.
  @ObservationIgnored var suppressLocalRecovery = false
  @ObservationIgnored var onConnectionStateChanged: (@MainActor () -> Void)?
  @ObservationIgnored var onAutomaticConnectionChanged: (@MainActor (Bool) -> Void)?
  @ObservationIgnored var onManagedConnectionLost: (@MainActor (DesktopLinkFailure, Bool) -> Void)?
  public private(set) var phoneOwnerChoices: NessaConversationList?
  public private(set) var pendingPhoneShares: [PhoneConversationShareIntent] = []
  public private(set) var phoneSharingMessage: String?
  public private(set) var phoneSharingLoadError: String?
  public private(set) var phoneSharingFailure: (any Error)?
  public var phoneSharingAvailable: Bool { conversationSharing != nil && nativeReceiverBound }
  public func needsPhoneSharing(in id: String) -> Bool {
    phoneSharingAvailable && (unavailableNativeIDs.contains(id) || views[id] == nil)
  }
  public private(set) var phoneProfile: PhoneProfileSnapshot?
  public private(set) var phoneSyncError: String?
  public private(set) var phoneSyncFailure: (any Error)?
  public private(set) var nativeHistoryReady = false
  public private(set) var nativeCommandReady = false
  public private(set) var acceptedLease: GatewayConnectionLease?
  private var nativeConfigured = false
  @ObservationIgnored private var nativeOfflineEligible = false
  private var nativeNeedsRestore = true
  @ObservationIgnored private var nativeReadTask: Task<Void, Never>?
  @ObservationIgnored private var nativeReadToken: UUID?
  @ObservationIgnored private var nativeReadTargets: Set<String> = []
  @ObservationIgnored private var nativeReadRequested = false
  private var unavailableNativeIDs: Set<String> = []
  @ObservationIgnored private var phoneStartupTask: Task<PhoneSyncStartup?, Error>?
  @ObservationIgnored private var phoneStartupToken: UUID?
  public private(set) var phoneSetupBusy = false
  public private(set) var phoneInvitations: [GatewayPairingStatus] = []
  @ObservationIgnored private var phoneSetupTask: Task<Bool, Never>?
  @ObservationIgnored private var phoneSetupToken: UUID?
  public var phoneSyncAvailable: Bool { phoneSync != nil }
  public var currentGatewayAddress: String? { profile?.address }
  public var currentSurfaceInstance: String? { profile?.instance }
  public var canLoadLegacyCredential: Bool {
    !nativeConfigured && !busy && (phoneSync == nil || !nativeNeedsRestore)
  }
  public private(set) var phoneDeliveries: [PhoneOutboxView] = []
  public private(set) var accessRevoked = false
  /// The gateway identity reported by the current authenticated session, if known.
  public private(set) var connectedGatewayID: String?
  /// The last desktop-link failure observed on this store's connection attempt, if any.
  public private(set) var lastLinkFailure: DesktopLinkFailure?
  /// True when the last handshake was refused as a duplicate by `GatewayRegistry`.
  public private(set) var admissionRefused = false
  public var conversationAuthorityReady: Bool {
    if phoneChat != nil { return !phoneSetupBusy && !accessRevoked }
    return !phoneSetupBusy && (!nativeConfigured || nativeCommandReady)
  }
  private var nativeReceiverBound: Bool {
    phoneProfile?.profile.phase != .retired && phoneProfile?.profile.nativeReceiver != nil
  }

  public init(
    service: MessagingService, credentials: any NessaCredentialStoring,
    preferences: any ChatPreferences, snapshots: PhoneSnapshotSession? = nil,
    recovery: ConnectionRecovery? = nil, phoneSync: (any PhoneSyncRunning)? = nil,
    conversationSharing: PhoneConversationSharing? = nil, phoneChat: PhoneProductChat? = nil,
    admit: (@Sendable (String) async -> Bool)? = nil,
    onConnectionRetired: (@Sendable () async -> Void)? = nil
  ) {
    self.credentials = credentials
    self.service = service
    self.preferences = preferences
    self.drafts = DraftShelf(preferences: preferences)
    self.startHabits = WorkStartHabits(preferences: preferences)
    let preference = preferences.strings(forKey: Self.automaticConnectionKey)
    automaticConnectionEnabled = preference == nil || preference == ["enabled"]
    self.snapshots = snapshots
    self.recovery = recovery
    self.phoneSync = phoneSync
    self.phoneChat = phoneChat
    self.conversationSharing = conversationSharing
    self.admit = admit
    self.onConnectionRetired = onConnectionRetired
    linkWait.begin()
  }
  deinit {
    recoveryTask?.cancel()
    for read in previewReads.values { read.task.cancel() }
  }
  /// The model owns admission and settlement; a dismissed sheet is only an observer.
  @discardableResult public func performPhoneSetup(_ operation: PhoneSetupOperation) async -> Bool {
    await performPhoneAction(.setup(operation))
  }
  @discardableResult public func performConversationSharing(
    _ operation: PhoneConversationSharingOperation
  ) async -> Bool {
    guard conversationSharing != nil else { return false }
    return await performPhoneAction(.sharing(operation))
  }
  private enum PhoneAction: Sendable {
    case setup(PhoneSetupOperation)
    case sharing(PhoneConversationSharingOperation)
    var requiresProductConnection: Bool {
      if case .setup(let operation) = self { return operation.requiresProductConnection }
      return true
    }
    var conversationID: String? {
      guard case .sharing(let operation) = self else { return nil }
      switch operation {
      case .share(let id): return id
      case .check(let intent), .retry(let intent): return intent.conversationID
      case .choices: return nil
      }
    }
  }
  private func performPhoneAction(_ operation: PhoneAction) async -> Bool {
    guard !Task.isCancelled, let phoneSync, foreground, !busy, !sending,
      phoneSetupTask == nil
    else { return false }
    if operation.requiresProductConnection {
      guard connected, acceptedLease != nil, profile != nil else { return false }
    }
    let original = profile
    let oldSnapshot = phoneProfile
    let oldOfflineEligible = nativeOfflineEligible
    let context = PhoneSetupContext(
      connection: original.map {
        PhoneProductConnection(
          address: $0.address, credential: $0.credential, instance: $0.instance)
      }, lease: acceptedLease, snapshot: oldSnapshot)
    let token = UUID()
    generation += 1
    let expected = generation
    // Sharing keeps this account and draft scope. Restart its feeds after settlement,
    // so the visible chat and its sheet remain owned during the operation.
    if case .setup = operation {
      connectionRevision += 1
      deliveryScopeRevision += 1
    }
    phoneSetupToken = token
    phoneSetupBusy = true
    nativeConfigured = true
    nativeHistoryReady = false
    nativeCommandReady = false
    nativeOfflineEligible = false
    nativeReadRequested = false
    nativeReadTargets = []
    snapshotLease = nil
    cancelPreviews()
    conversations = []
    views = [:]
    waitingReviews = nil
    previewViews = [:]
    previewStamps = [:]
    viewCursors = [:]
    readVersions = [:]
    unlistedCreations = [:]
    unavailableNativeIDs = []
    pendingDeletionIDs = []
    if case .setup = operation {
      pendingCommands = []
      pendingLoadError = nil
      commandActions = [:]
      checkingCommands = []
      acknowledgedCommands = []
      acknowledgmentOrder = []
    }
    phoneInvitations = []
    phoneSharingMessage = nil
    if case .setup = operation {
      phoneOwnerChoices = nil
      pendingPhoneShares = []
      phoneSharingFailure = nil
    }
    let startup = phoneStartupTask
    let read = nativeReadTask
    let task = Task { [weak self] in
      guard let self else { return false }
      defer {
        if self.phoneSetupToken == token {
          self.phoneSetupToken = nil
          self.phoneSetupTask = nil
          self.phoneSetupBusy = false
          if case .sharing = operation, self.generation == expected, self.foreground,
            self.profile == original, self.acceptedLease == context.lease
          {
            self.connectionRevision += 1
          }
          if !self.connected { self.startRecovery() }
        }
      }
      _ = try? await startup?.value
      await read?.value
      do {
        let current: @Sendable () async throws -> Void = { [weak self] in
          guard let self else { throw PhoneSetupRefusal.changed }
          try await self.checkPhoneSetup(
            token, generation: expected, original: original, context: context,
            needsConnection: operation.requiresProductConnection)
        }
        let result: PhoneSetupResult
        let shared: PhoneConversationSharingResult?
        switch operation {
        case .setup(let choice):
          shared = nil
          result = try await PhoneSetupActions(service: self.service, sync: phoneSync)
            .perform(choice, context: context, current: current)
        case .sharing(let choice):
          guard let sharing = self.conversationSharing else { throw PhoneSetupRefusal.unavailable }
          let value = try await sharing.perform(choice, context: context, current: current)
          shared = value
          result = .init(snapshot: value.snapshot)
        }
        try self.checkPhoneSetup(
          token, generation: expected, original: original, context: context,
          needsConnection: operation.requiresProductConnection)
        self.phoneProfile = result.snapshot
        self.nativeNeedsRestore = false
        self.phoneInvitations = result.invitations ?? []
        self.phoneSyncFailure = nil
        self.phoneSyncError = nil
        if let shared {
          if let choices = shared.choices { self.phoneOwnerChoices = choices }
          if let grants = shared.shares,
            let credential = shared.snapshot.profile.pairingStatus?.credentialID
          {
            self.phoneSharingMessage =
              grants.contains {
                $0.credentialId.utf8.elementsEqual(credential.utf8)
              } ? "Read access enabled." : "Not shared with this phone."
          }
          self.phoneSharingFailure = nil
        }
        if let selected = result.snapshot?.profile {
          if case .setup(.prepare) = operation, let original {
            self.nativeOfflineEligible =
              selected.productAddress.utf8.elementsEqual(original.address.utf8)
              && selected.instance.utf8.elementsEqual(original.instance.utf8)
          } else {
            self.nativeOfflineEligible =
              oldOfflineEligible
              && oldSnapshot?.profile.sameSetup(as: selected) == true
          }
        }
        if self.nativeReceiverBound {
          await self.loadNativeDisplay(
            operation.conversationID.map { [$0] } ?? [], admittedSetup: token)
        }
        await self.refreshPhoneShareIntents(generation: expected)
        guard self.generation == expected, self.foreground else { return false }
        await self.refreshPendingCommands()
        try self.checkPhoneSetup(
          token, generation: expected, original: original, context: context,
          needsConnection: operation.requiresProductConnection)
        return true
      } catch {
        guard self.generation == expected, self.foreground,
          self.phoneSetupToken == token, self.profile == original
        else { return false }
        self.phoneSyncFailure = error
        if case .sharing = operation {
          self.phoneSharingFailure = error
          self.phoneSharingMessage = "Sharing needs attention. Check or retry the original request."
          await self.refreshPhoneShareIntents(generation: expected)
          guard self.generation == expected, self.foreground, self.profile == original else {
            return false
          }
        }
        self.phoneSyncError = "Phone sync needs attention."
        // Metadata is recovery information, never a substitute for admitted native history.
        if let registry = try? await phoneSync.savedProfiles(),
          self.generation == expected, self.foreground, self.profile == original
        {
          let captured =
            (error as? PhoneSetupFailure)?.snapshot
            ?? (error as? PhoneConversationSharingFailure)?.snapshot
          var underlying: any Error = error
          if let setup = underlying as? PhoneSetupFailure { underlying = setup.underlying }
          if let sharing = underlying as? PhoneConversationSharingFailure {
            underlying = sharing.underlying
          }
          if let runtime = underlying as? PhoneSyncRuntimeFailure {
            underlying = runtime.underlying
          }
          let coordination = underlying as? PhoneProfileCoordinationFailure
          let selected = registry.profiles.first { $0.id == registry.selected }
          let same = selected.map { captured?.profile.sameSetup(as: $0) == true } ?? false
          let failureMatches = coordination?.profileID == registry.selected
          self.phoneProfile = try? PhoneProfileSnapshot(
            registry: registry,
            local: failureMatches ? coordination?.local : (same ? captured?.local : nil),
            nativeStatus: failureMatches
              ? coordination?.nativeStatus
              : (same ? captured?.nativeStatus : nil),
            source: failureMatches ? coordination?.source : (same ? captured?.source : nil),
            activationStopped: same ? captured?.activationStopped : nil,
            nativeRefresh: failureMatches
              ? coordination?.nativeRefresh
              : (same ? captured?.nativeRefresh : nil))
        }
        return false
      }
    }
    phoneSetupTask = task
    return await task.value
  }
  private func refreshPhoneShareIntents(generation expected: Int) async {
    guard let conversationSharing, let selected = phoneProfile?.profile, foreground else { return }
    do {
      let values = try await conversationSharing.pending(profileID: selected.id)
      guard generation == expected, foreground,
        phoneProfile?.profile.sameSetup(as: selected) == true
      else { return }
      pendingPhoneShares = values
      phoneSharingLoadError = nil
    } catch {
      guard generation == expected, foreground,
        phoneProfile?.profile.sameSetup(as: selected) == true
      else { return }
      pendingPhoneShares = []
      phoneSharingLoadError = "Saved sharing requests unavailable."
      phoneSharingFailure = error
    }
  }
  private func clearPhoneSharing() {
    phoneOwnerChoices = nil
    pendingPhoneShares = []
    phoneSharingMessage = nil
    phoneSharingLoadError = nil
    phoneSharingFailure = nil
  }
  private func checkPhoneSetup(
    _ token: UUID, generation expected: Int, original: Profile?, context: PhoneSetupContext,
    needsConnection: Bool
  ) throws {
    guard foreground, generation == expected, phoneSetupToken == token,
      profile == original, acceptedLease == context.lease,
      !needsConnection || connected
    else { throw PhoneSetupRefusal.changed }
  }

  /// A message's reaction, saved under any of its anchors; the oldest saved one wins.
  public func reaction(message: ConversationMessage, in conversation: String) -> String? {
    savedReaction(message, in: conversation).flatMap { reactions[$0] }
  }
  private func savedReaction(_ message: ConversationMessage, in conversation: String) -> String? {
    message.anchors.lazy.map { conversation + ":" + $0 }.first { self.reactions[$0] != nil }
  }
  /// The reaction saved under one anchor.
  public func reaction(message anchor: String, in conversation: String) -> String? {
    reactions[conversation + ":" + anchor]
  }
  public func react(_ emoji: String, message anchor: String, in conversation: String) {
    react(
      emoji,
      message: ConversationMessage(
        id: anchor, turnID: "", author: "", outgoing: false, content: .text("")),
      in: conversation)
  }
  public func react(_ emoji: String, message: ConversationMessage, in conversation: String) {
    let key = savedReaction(message, in: conversation) ?? conversation + ":" + message.id
    if reactions[key] == emoji {
      reactions.removeValue(forKey: key)
    } else {
      reactions[key] = emoji
    }
    preferences.save(reactions, forKey: reactionKey)
  }
  public var attachmentPolicy: AttachmentPolicy { service.attachmentPolicy }
  public func replies(in conversation: String) -> [String: String] {
    let prefix = conversation + ":"
    return Dictionary(
      uniqueKeysWithValues: replyTargets.compactMap { key, value in
        key.hasPrefix(prefix) ? (String(key.dropFirst(prefix.count)), value) : nil
      })
  }
  /// What the reader sees of a chat: the gateway's view, with the turns read before it in
  /// front, and each message the gateway sent again folded into one.
  public func shownView(_ id: String) -> NessaConversationView? { shown(id)?.view }
  /// The line above a message the gateway is sending, or sent, again.
  public func retryCaption(_ turnID: String, in id: String) -> RetryCaption? {
    shown(id)?.fold.captions[turnID]
  }
  /// The try a shown message stands for now, which Stop stops.
  public func currentExecution(_ turnID: String, in id: String) -> String {
    shown(id)?.fold.current[turnID] ?? turnID
  }
  /// The shown message a try belongs to: itself, or the first try of the chain it was folded
  /// into. Permissions and reviews name the try; rows are named by the chain.
  public func shownTurn(of executionID: String, in id: String) -> String {
    shown(id)?.fold.row[executionID] ?? executionID
  }
  /// A page before what is shown is being read.
  public func loadingEarlier(_ id: String) -> Bool { paging[id]?.loading ?? false }
  /// The last page read before what is shown did not get through.
  public func earlierFailed(_ id: String) -> Bool { paging[id]?.pageFailed ?? false }
  /// The reader reached the top of what is shown: read the page before it.
  public func loadEarlier(_ id: String) {
    guard connected, paging[id] != nil else { return }
    let request = paging[id]?.wantEarlier()
    shownCache.removeValue(forKey: id)
    run(request, in: id)
  }
  /// The reader left the chat, and nothing on the way back shows it.
  public func readerLeft(_ id: String) {
    paging[id]?.readerLeft()
    shownCache.removeValue(forKey: id)
  }
  private func shown(_ id: String) -> Shown? {
    if let cached = shownCache[id] { return cached }
    guard let base = paging[id]?.shown ?? views[id] else { return nil }
    let fold = RetryFold(
      base.messages, serverNowMs: base.serverNowMs, receivedAt: viewReceivedAt[id] ?? Date())
    var view = base
    view.messages = fold.turns
    let value = Shown(view: view, fold: fold)
    shownCache[id] = value
    return value
  }
  private func viewsChanged(from old: [String: NessaConversationView]) {
    let now = Date()
    for (id, view) in views where old[id] != view {
      viewReceivedAt[id] = now
      shownCache.removeValue(forKey: id)
      var state = paging[id] ?? EarlierPaging()
      let request = state.viewArrived(view)
      paging[id] = state
      run(request, in: id)
    }
    for id in old.keys where views[id] == nil {
      viewReceivedAt.removeValue(forKey: id)
      shownCache.removeValue(forKey: id)
      // Kept, reset: a read still under way for the chat it let go answers nothing.
      paging[id]?.reset()
    }
  }
  /// Runs one read the chat's scroll-back asked for and hands it what the read found.
  private func run(_ request: EarlierPaging.Request?, in id: String) {
    guard let request else { return }
    let service = service
    Task { [weak self] in
      let answer = await service.answer(request.read, in: id)
      guard let self else { return }
      let next = self.paging[id]?.answered(request.token, answer)
      self.shownCache.removeValue(forKey: id)
      self.run(next, in: id)
    }
  }
  public func replyProjection(in conversation: String) -> ConversationReplies {
    let name = agentName(for: conversation)
    let turns = shownView(conversation)?.messages ?? []
    let targets = replies(in: conversation)
    // Hydration can replace a view without a live apply. Reuse requires the
    // same inputs, including the initially absent history and saved reply links.
    if let cached = replyProjections[conversation], cached.name == name,
      cached.turns == turns, cached.targets == targets
    {
      return cached.value
    }
    let value = ConversationReplies(
      turns: turns, targets: targets, agentName: name)
    replyProjections[conversation] = ReplyProjection(
      name: name, turns: turns, targets: targets, value: value)
    return value
  }
  public func imageData(for attachment: NessaStoredAttachment) async -> Data? {
    try? await service.imageData(for: attachment)
  }
  /// Hands a chat file's bytes, read from this computer's gateway, to `sink` as they arrive.
  nonisolated func readFile(
    _ file: NessaFileAttachment, conversationID: String,
    into sink: @escaping @Sendable (Data) throws -> Void
  ) async throws {
    try await service.readFile(file, conversationID: conversationID, into: sink)
  }
  public func isPinned(_ agent: String) -> Bool { pinnedChats.contains(agent) }
  public func canTogglePin(_ agent: String) -> Bool {
    isPinned(agent) || pinnedChats.count < NessaPinPolicy.maximumAgents
  }
  public func togglePin(_ agent: String) {
    guard canTogglePin(agent) else { return }
    if isPinned(agent) { pinnedChats.removeAll { $0 == agent } } else { pinnedChats.append(agent) }
    preferences.save(pinnedChats, forKey: pinKey)
  }
  public func isProjectPinned(_ channelID: String) -> Bool {
    pinnedProjects.contains(channelID)
  }
  public func toggleProjectPin(_ channelID: String) {
    if isProjectPinned(channelID) {
      pinnedProjects.removeAll { $0 == channelID }
    } else {
      pinnedProjects.append(channelID)
    }
    guard !pinnedProjectsKey.isEmpty else { return }
    preferences.save(pinnedProjects, forKey: pinnedProjectsKey)
  }
  public func markUnread(_ agent: String) {
    if !unreadChats.contains(agent) { unreadChats.append(agent) }
    saveStatus()
  }
  public func toggleAlerts(_ agent: String) {
    if mutedChats.contains(agent) {
      mutedChats.removeAll { $0 == agent }
    } else {
      mutedChats.append(agent)
    }
    saveStatus()
  }
  private func saveStatus() {
    preferences.save(unreadChats, forKey: statusKey + ".unread")
    preferences.save(mutedChats, forKey: statusKey + ".muted")
  }
  /// Words named a chat no list has, which may be an archived one: those are read, once a
  /// connection.
  func findNamedChats() {
    guard connected, soughtNamedChats != generation else { return }
    soughtNamedChats = generation
    Task { await loadArchived(quietly: true) }
  }
  /// Reads the gateway's archived chats. `quietly` where nobody asked for them.
  public func loadArchived(quietly: Bool = false) async {
    guard connected else { return }
    let expected = generation
    do {
      let list = try await service.listArchived()
      guard generation == expected else { return }
      archivedConversations = list.conversations.filter {
        !deletedIDs.contains($0.id) && !pendingDeletionIDs.contains($0.id)
      }
      let listed = Set(conversations.map(\.id))
      let missing = archivedConversations.filter { !listed.contains($0.id) }
      if !missing.isEmpty { conversations += missing }
    } catch {
      guard generation == expected, !quietly else { return }
      self.error = error.localizedDescription
    }
  }
  /// Archives or unarchives a chat on the gateway, then moves its row between the lists.
  /// The inbox feed and the next archived read agree once the gateway has applied it.
  public func setArchived(_ archived: Bool, conversationID: String) async {
    guard connected else {
      error = NessaGatewayError.disconnected.localizedDescription
      return
    }
    let expected = generation
    do {
      try await service.setArchived(archived, conversationID: conversationID)
    } catch {
      guard generation == expected else { return }
      self.error = error.localizedDescription
      return
    }
    guard generation == expected else { return }
    if archived {
      if let row = conversations.first(where: { $0.id == conversationID }),
        !archivedConversations.contains(where: { $0.id == conversationID })
      {
        archivedConversations.insert(row, at: 0)
      }
      if isPinned(conversationID) { togglePin(conversationID) }
    } else {
      archivedConversations.removeAll { $0.id == conversationID }
    }
  }
  public func deleteConversations(_ ids: Set<String>) async {
    let expectedGeneration = generation
    let targets = ids.filter { id in conversations.contains(where: { $0.id == id }) }
    pendingDeletionIDs.formUnion(targets)
    defer {
      if generation == expectedGeneration { pendingDeletionIDs.subtract(targets) }
    }
    for id in targets.sorted() {
      guard generation == expectedGeneration, !Task.isCancelled else { return }
      await deleteConversation(for: id)
    }
  }
  public func previewState(for identifier: String) -> PreviewState {
    guard let id = existingConversationID(for: identifier), !isDeleting(identifier),
      !deletedIDs.contains(id)
    else { return .unavailable }
    if let view = views[id] ?? previewViews[id] {
      return view.messages.isEmpty ? .empty : .available(view)
    }
    return loadingPreviews.contains(id) ? .loading : .unavailable
  }
  public func loadPreview(_ identifier: String) async {
    guard let id = existingConversationID(for: identifier), !isDeleting(identifier),
      !deletedIDs.contains(id), views[id] == nil, previewViews[id] == nil || previewIsStale(id)
    else { return }
    if let read = previewReads[id] {
      await read.task.value
      return
    }
    if nativeConfigured {
      guard nativeReceiverBound else { return }
      await loadNativeDisplay([id])
      return
    }
    guard connected else { return }
    let expected = generation
    let version = readVersions[id] ?? 0
    let token = UUID()
    // The chat's last change as listed when the read starts: a later one makes it stale.
    let stamp = conversations.first { $0.id == id }?.updatedAtMs ?? 0
    // The model owns this read; dismissing one observer must not cancel another.
    let task = Task { [weak self, service] in
      do {
        let result = try await service.read(id)
        self?.finishPreview(
          result, id: id, token: token, generation: expected, version: version, stamp: stamp)
      } catch {
        self?.finishPreview(
          nil, id: id, token: token, generation: expected, version: version, stamp: stamp)
      }
    }
    previewReads[id] = PreviewRead(token: token, task: task)
    loadingPreviews.insert(id)
    await task.value
  }
  private func finishPreview(
    _ result: NessaConversationView?, id: String, token: UUID, generation expected: Int,
    version: Int, stamp: Double
  ) {
    guard previewReads[id]?.token == token else { return }
    previewReads.removeValue(forKey: id)
    loadingPreviews.remove(id)
    guard generation == expected, !Task.isCancelled, !deletedIDs.contains(id),
      !pendingDeletionIDs.contains(id), (readVersions[id] ?? 0) == version,
      let result, result.conversationId == id
    else { return }
    previewStamps[id] = stamp
    previewViews[id] = result
  }
  /// A saved preview is stale once the list says its chat changed after it was read.
  private func previewIsStale(_ id: String) -> Bool {
    guard previewViews[id] != nil, let stamp = previewStamps[id],
      let row = conversations.first(where: { $0.id == id })
    else { return false }
    return row.updatedAtMs > stamp
  }
  /// Whether `loadPreview` would read the chat: it isn't followed live and has no saved
  /// preview, or only one older than the chat's last change.
  public func previewNeedsRead(_ identifier: String) -> Bool {
    guard let id = existingConversationID(for: identifier), !isDeleting(identifier),
      !deletedIDs.contains(id), views[id] == nil
    else { return false }
    return previewViews[id] == nil || previewIsStale(id)
  }
  private func cancelPreviews(_ id: String? = nil) {
    if let id {
      previewReads.removeValue(forKey: id)?.task.cancel()
      loadingPreviews.remove(id)
    } else {
      let reads = previewReads.values
      previewReads = [:]
      loadingPreviews = []
      for read in reads { read.task.cancel() }
    }
  }
  public func existingConversationID(for identifier: String) -> String? {
    conversations.contains { $0.id == identifier } ? identifier : agentThreads[identifier]
  }
  public func chatName(_ id: String) -> String {
    conversations.first { $0.id == id }?.title ?? agentName(for: id)
  }
  /// The chat that words name by `id`; nil for one this person can't open.
  func namedChat(_ id: String) -> NamedChat? {
    guard !isDeleting(id), let row = conversations.first(where: { $0.id == id }) else { return nil }
    let title = row.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return NamedChat(
      id: id, title: title.isEmpty ? agentName(for: id) : title, agent: knownAgent(for: id))
  }
  public func hasConversation(_ agent: String) -> Bool { existingConversationID(for: agent) != nil }
  public func deleteConversation(for agent: String) async {
    let token = UUID()
    let task = Task { await self.performDeleteConversation(for: agent) }
    deletionDrains[token] = task
    await task.value
    deletionDrains.removeValue(forKey: token)
  }
  private func performDeleteConversation(for agent: String) async {
    guard connected, conversationAuthorityReady, let id = existingConversationID(for: agent) else {
      return
    }
    let currentGeneration = generation
    guard await validateNativeCommand(id, generation: currentGeneration) else { return }
    pendingDeletionIDs.insert(id)
    cancelPreviews(id)
    listVersion += 1
    readVersions[id, default: 0] += 1
    defer {
      if generation == currentGeneration { pendingDeletionIDs.remove(id) }
    }
    do {
      try await service.delete(id)
      guard generation == currentGeneration else { return }
      await removeDeletedConversation(id, identifier: agent)
    } catch {
      if generation == currentGeneration {
        self.error = error.localizedDescription
        // The inbox excludes archived chats, so its absence cannot prove deletion.
        try? await refreshList()
        guard generation == currentGeneration else { return }
        if nativeConfigured {
          await loadNativeDisplay([id])
          return
        }
        do { _ = try await service.read(id) } catch {
          let behavior =
            (error as? GatewayProductRejection)?.behavior ?? error as? NessaGatewayError
          if case .conversationNotFound = behavior, generation == currentGeneration {
            await removeDeletedConversation(id, identifier: agent)
          }
          // An uncertain read preserves the cached chat and preferences.
        }
      }
    }
  }
  private func removeDeletedConversation(_ id: String, identifier agent: String) async {
    let identifiers = Set(agentThreads.compactMap { $0.value == id ? $0.key : nil } + [id, agent])
    deletedIDs.insert(id)
    unlistedCreations.removeValue(forKey: id)
    listVersion += 1
    readVersions[id, default: 0] += 1
    conversationAgents.removeValue(forKey: id)
    preferences.save(conversationAgents, forKey: identityKey)
    agentThreads = agentThreads.filter { $0.value != id }
    preferences.save(agentThreads, forKey: threadKey)
    previewViews.removeValue(forKey: id)
    previewStamps.removeValue(forKey: id)
    unreadChats.removeAll { identifiers.contains($0) }
    mutedChats.removeAll { identifiers.contains($0) }
    archivedConversations.removeAll { $0.id == id }
    saveStatus()
    for identifier in identifiers where isPinned(identifier) { togglePin(identifier) }
    conversations.removeAll { $0.id == id }
    views.removeValue(forKey: id)
    reactions = reactions.filter { !$0.key.hasPrefix(id + ":") }
    preferences.save(reactions, forKey: reactionKey)
    drafts.remove(id)
    replyTargets = replyTargets.filter { !$0.key.hasPrefix(id + ":") }
    preferences.save(replyTargets, forKey: replyKey)
    replyProjections.removeValue(forKey: id)
    if let snapshotLease { await snapshots?.remove(id, lease: snapshotLease) }
  }
  public func openAgent(_ agent: String) async -> String? {
    if let id = agentThreads[agent] {
      let currentGeneration = generation
      await refresh(id)
      guard generation == currentGeneration, views[id] != nil else { return nil }
      if unreadChats.contains(agent) {
        unreadChats.removeAll { $0 == agent }
        saveStatus()
      }
      return id
    }
    return await create(agent: agent)
  }
  public func agentID(for conversationID: String) -> String? {
    agentThreads.first { $0.value == conversationID }?.key
  }
  /// The gateway's name for the agent of a chat, open or not.
  func knownAgent(for conversationID: String) -> String? {
    conversationAgents[conversationID] ?? agentID(for: conversationID)
  }
  public func agentName(for conversationID: String) -> String {
    let agentID = knownAgent(for: conversationID)
    return agentProfiles.first { $0.id == agentID }?.displayName ?? agentID?.capitalized
      ?? agentProfiles.first?.displayName ?? "Agent"
  }
  public var hasSavedConnection: Bool {
    savedReconnectGatewayAddress != nil
  }
  public var savedReconnectGatewayAddress: String? {
    if let originalConnection { return originalConnection.address }
    if let saved = phoneProfile?.profile { return saved.productAddress }
    guard let saved = preferences.mapping(forKey: Self.savedConnectionKey),
      let address = saved["address"], saved["instance"] != nil,
      !(credentials.load() ?? "").isEmpty
    else { return nil }
    return address
  }
  private func setAutomaticConnection(_ enabled: Bool) {
    automaticConnectionEnabled = enabled
    preferences.save([enabled ? "enabled" : "disabled"], forKey: Self.automaticConnectionKey)
    onAutomaticConnectionChanged?(enabled)
  }
  /// True while a dial, recovery attempt, or route connect task is in flight.
  var isConnecting: Bool { busy || reconnecting || connectingWay != nil }

  /// Syncs in-memory automatic connection preference from shared `preferences`.
  func reloadAutomaticConnectionPreference() {
    let preference = preferences.strings(forKey: Self.automaticConnectionKey)
    automaticConnectionEnabled = preference == nil || preference == ["enabled"]
  }
  /// Persists automatic connection as enabled without triggering a redundant
  /// registry callback while `GatewaysViewModel` is coordinating a transition.
  func enableAutomaticConnection() {
    automaticConnectionEnabled = true
    preferences.save(["enabled"], forKey: Self.automaticConnectionKey)
  }
  /// Suspends this store and clears its route state when another gateway becomes current,
  /// so switching back later enters cleanly through `RouteMachine`.
  func deactivateRoute() async {
    connectAttempt += 1
    connectingWay = nil
    await serially {
      self.routeState.taken = nil
      await self.suspendConnection()
    }
  }
  /// Demotes this store from the current route without tearing down an
  /// already-connected session: stops local recovery and clears `routeState.taken`
  /// so a future promotion re-enters cleanly if the session later closes.
  func demoteFromCurrentRoute() async {
    stopRecovery()
    if !connected {
      connectAttempt += 1
      connectingWay = nil
    }
    await serially {
      self.routeState.taken = nil
    }
  }
  /// Stops any in-flight local `ConnectionRecovery` loop without tearing down
  /// an already-connected session (used when demoting a current store to a
  /// registry-managed non-current entry).
  func stopRecovery() {
    recoveryTask?.cancel()
    recoveryTask = nil
    reconnecting = false
  }
  /// Adopts an already-live linked connection into `RouteMachine` state when
  /// promoting a non-current live store to become current without re-dialing.
  func adoptLiveRoute(
    _ way: WayIn, address: String, instance: String,
    hosted: (any HostedProductOpening)?, linked: (any LinkedProductOpening)?
  ) async {
    let offer = Offer(
      way: way, address: address, instance: instance, hosted: hosted, linked: linked,
      explicit: false)
    self.offer = offer
    offeredWay = way
    await serially {
      self.routeState.taken = way
    }
  }
  public func reconnectSavedConnection() async {
    if let originalConnection {
      await connect(
        address: originalConnection.address, credential: originalConnection.credential,
        instance: originalConnection.instance)
    } else if let saved = phoneProfile?.profile {
      await connect(
        address: saved.productAddress, credential: "", instance: saved.instance,
        restoringSavedProfile: true)
    } else if let saved = preferences.mapping(forKey: Self.savedConnectionKey),
      let address = saved["address"], let instance = saved["instance"],
      let credential = credentials.load(), !credential.isEmpty
    {
      await connect(address: address, credential: credential, instance: instance)
    }
  }
  /// Persist local network intent, then retain one physical retirement owner.
  public func manualDisconnect() async {
    setAutomaticConnection(false)
    await retireConnection(background: false)
  }

  private func restoreDisconnectedHistory() async {
    await retirementTask?.value
    guard foreground, !automaticConnectionEnabled else { return }
    generation += 1
    let expected = generation
    busy = true
    defer { if generation == expected { busy = false } }
    connected = false
    acceptedLease = nil
    nativeCommandReady = false
    do {
      if let phoneSync {
        nativeConfigured = true
        snapshotLease = nil
        let startupToken = UUID()
        let startup = Task { try await phoneSync.passiveStartup() }
        phoneStartupTask = startup
        phoneStartupToken = startupToken
        defer {
          if phoneStartupToken == startupToken {
            phoneStartupTask = nil
            phoneStartupToken = nil
          }
        }
        let restored = try await startup.value
        guard generation == expected, foreground, !automaticConnectionEnabled else { return }
        adoptPassiveSnapshot(restored?.snapshot, connection: restored?.connection)
        nativeConfigured = restored != nil
        nativeNeedsRestore = false
        if let connection = restored?.connection {
          let selected = Profile(
            address: connection.address, credential: connection.credential,
            instance: connection.instance)
          profile = selected
          originalConnection = selected
          nativeOfflineEligible = true
          loadPreferences(selected)
          await loadPassiveNativeDisplay()
          return
        }
        if nativeConfigured { return }
      }
      let selected: Profile?
      if let originalConnection {
        selected = originalConnection
      } else if let saved = preferences.mapping(forKey: Self.savedConnectionKey),
        let address = saved["address"], let instance = saved["instance"],
        let credential = credentials.load(), !credential.isEmpty
      {
        selected = Profile(address: address, credential: credential, instance: instance)
      } else {
        selected = nil
      }
      guard let selected else { return }
      profile = selected
      originalConnection = selected
      loadPreferences(selected)
      try await hydrate(selected, generation: expected)
    } catch {
      guard generation == expected, foreground else { return }
      phoneSyncFailure = error
      phoneSyncError = "Saved chats unavailable."
      if let phoneSync, let registry = try? await phoneSync.savedProfiles(), generation == expected,
        foreground
      {
        let saved = try? PhoneProfileSnapshot(
          registry: registry, local: nil, nativeStatus: nil, source: nil)
        adoptPassiveSnapshot(saved, connection: nil)
      }
    }
  }

  private func adoptPassiveSnapshot(
    _ snapshot: PhoneProfileSnapshot?, connection: PhoneProductConnection?
  ) {
    let selected = connection.map {
      Profile(address: $0.address, credential: $0.credential, instance: $0.instance)
    }
    let previous = phoneProfile?.profile
    let next = snapshot?.profile
    let sameNative =
      previous.map { old in
        next.map {
          old.sameSetup(as: $0) && old.phase == $0.phase
            && old.hasRetirementEvidence == $0.hasRetirementEvidence
            && PhonePairingCorrelation.equal(old.nativeReceiver ?? "", $0.nativeReceiver ?? "")
        } ?? false
      } ?? (next == nil)
    let sameIssued =
      phoneProfile?.local == snapshot?.local
      && PhonePairingCorrelation.equal(
        phoneProfile?.local?.issued?.credential ?? "", snapshot?.local?.issued?.credential ?? "")
      && PhonePairingCorrelation.equal(
        phoneProfile?.local?.issued?.receiver ?? "", snapshot?.local?.issued?.receiver ?? "")
    if !sameNative || !sameIssued || (next != nil && profile != selected) {
      deliveryScopeRevision += 1
      cancelPreviews()
      clearPhoneSharing()
      nativeOfflineEligible = false
      conversations = []
      views = [:]
      waitingReviews = nil
      previewViews = [:]
      previewStamps = [:]
      replyProjections = [:]
      viewCursors = [:]
      readVersions = [:]
      unlistedCreations = [:]
      unavailableNativeIDs = []
      deletedIDs = []
      pendingDeletionIDs = []
      pendingCommands = []
      pendingLoadError = nil
      acknowledgedCommands = []
      acknowledgmentOrder = []
      commandActions = [:]
      checkingCommands = []
      pinnedChats = []
      pinnedProjects = []
      unreadChats = []
      mutedChats = []
      archivedConversations = []
      reactions = [:]
      replyTargets = [:]
      agentProfiles = []
      conversationAgents = [:]
      agentThreads = [:]
      profile = nil
      originalConnection = nil
      snapshotLease = nil
      nativeHistoryReady = false
      nativeCommandReady = false
    }
    phoneProfile = snapshot
  }

  private func loadPassiveNativeDisplay(_ targets: Set<String> = []) async {
    guard !automaticConnectionEnabled, !connected, foreground, let phoneSync, nativeReceiverBound
    else { return }
    if nativeNeedsRestore {
      await restoreDisconnectedHistory()
      guard !nativeNeedsRestore, nativeConfigured, nativeReceiverBound else { return }
    }
    if let current = nativeReadTask { await current.value }
    guard !automaticConnectionEnabled, !connected, foreground else { return }
    let expected = generation
    let token = UUID()
    let task = Task { [weak self] in
      guard let self else { return }
      await self.performPassiveNativeDisplay(phoneSync, targets: targets, expected: expected)
      if self.nativeReadToken == token {
        self.nativeReadTask = nil
        self.nativeReadToken = nil
      }
    }
    nativeReadToken = token
    nativeReadTask = task
    await task.value
  }

  private func performPassiveNativeDisplay(
    _ phoneSync: any PhoneSyncRunning, targets: Set<String>, expected: Int
  ) async {
    do {
      let result = try await phoneSync.passiveDisplay(
        conversations: Array(targets.sorted().prefix(20)), revision: UUID())
      guard generation == expected, foreground, !automaticConnectionEnabled, !connected else {
        return
      }
      phoneProfile = result.snapshot
      nativeHistoryReady = true
      nativeCommandReady = false
      phoneSyncFailure = nil
      phoneSyncError = nil
      for id in result.catalogue.pages.flatMap({ $0.entries.filter(\.deleted).map { $0.key.id } }) {
        await removeDeletedConversation(id, identifier: id)
        guard generation == expected, foreground, !automaticConnectionEnabled, !connected else {
          return
        }
      }
      guard generation == expected, foreground, !automaticConnectionEnabled, !connected else {
        return
      }
      _ = applyList(result.catalogue.list)
      for (id, read) in result.transcripts {
        guard !deletedIDs.contains(id), !pendingDeletionIDs.contains(id) else { continue }
        switch read {
        case .available(let value):
          if case .available(let projection) = value.value.view {
            unavailableNativeIDs.remove(id)
            apply(projection.display, to: id)
          }
        case .failed(let failure):
          unavailableNativeIDs.insert(id)
          views.removeValue(forKey: id)
          previewViews.removeValue(forKey: id)
          previewStamps.removeValue(forKey: id)
          replyProjections.removeValue(forKey: id)
          phoneSyncFailure = failure
          phoneSyncError = "Saved conversation unavailable."
        }
      }
    } catch {
      guard generation == expected, foreground else { return }
      nativeHistoryReady = false
      nativeCommandReady = false
      conversations = []
      views = [:]
      waitingReviews = nil
      previewViews = [:]
      previewStamps = [:]
      replyProjections = [:]
      phoneSyncFailure = error
      phoneSyncError = "Saved chats unavailable."
    }
  }

  public func savedCredential() -> String { credentials.load() ?? "" }
  /// Connect to the paired Mac over its native link: the whole product
  /// session, as the owner's phone, with no gateway address or credential.
  func connectLinked(
    _ desktop: LinkedDesktop, instance: String, products: any LinkedProductOpening,
    automatically: Bool = false,
    stillWanted: @MainActor () -> Bool = { true }
  ) async {
    let stored = await products.storedDesktop(id: desktop.id)
    guard stillWanted() else { return }
    let knownGatewayID: String? =
      [stored?.gatewayID, desktop.gatewayID, linkedDesktop?.id == desktop.id ? linkedDesktop?.gatewayID : nil]
      .compactMap { $0 }
      .first { !$0.isEmpty }
    let resolved =
      if let knownGatewayID, desktop.gatewayID != knownGatewayID {
        desktop.binding(gatewayID: knownGatewayID)
      } else {
        desktop
      }
    linkedDesktop = resolved
    linkedProducts = products
    offeredWay = .desktop(resolved)
    await connect(
      Profile(
        address: resolved.address, credential: "", instance: instance,
        linked: .desktop(resolved.id)),
      restoringSavedProfile: false, automatically: automatically)
  }
  /// Connect to the organization's hosted gateway with this phone's sign-in
  /// there: the whole product session, as the signed-in person.
  func connectHosted(
    _ organization: HostedOrganization, instance: String, products: any HostedProductOpening
  ) async {
    hostedOrganization = organization
    hostedProducts = products
    offeredWay = .organization(organization)
    await connect(
      Profile(
        address: organization.origin, credential: "", instance: instance,
        linked: .organization(organization.origin)),
      restoringSavedProfile: false, automatically: false)
  }
  /// Try the link again, whichever way it goes, the saved gateway included.
  public func tryAgain() async {
    guard !connected else { return }
    if let profile, profile.linked == nil, offer.map({ $0.way == .saved }) ?? true {
      // A launch that couldn't read the saved credential left none here to try again with.
      if profile.credential.isEmpty {
        await reconnectSavedConnection()
      } else {
        await reconnectDeliveryState()
      }
    } else {
      await reconnectLinked()
    }
  }
  /// Try the paired Mac or the organization again after its connection
  /// failed, or after Disconnect: the person asking for the way in.
  public func reconnectLinked() async {
    guard !connected else { return }
    // Only a Mac or an organization is retried here: the saved gateway comes
    // back through Connect, so pulling to refresh never undoes Disconnect.
    if let offer, offer.way != .saved {
      return await enter(
        offer.way, address: offer.address, instance: offer.instance, hosted: offer.hosted,
        linked: offer.linked, explicit: true)
    }
    switch profile?.linked {
    case .organization:
      guard let organization = hostedOrganization, let products = hostedProducts else { return }
      await connectHosted(organization, instance: profile?.instance ?? "", products: products)
    default:
      guard let desktop = linkedDesktop, let products = linkedProducts else { return }
      await connectLinked(desktop, instance: profile?.instance ?? "", products: products)
    }
  }
  /// Forgets a route: the session lets go of it, `remove` deletes its
  /// record, and no `enter` takes that route until the removal has settled,
  /// whether it removed the record or not.
  public func forget(_ way: WayIn, removing remove: @MainActor () async -> Void) async {
    await serially { await self.apply(.forgetBegan(way)) }
    await remove()
    await serially { await self.apply(.forgetEnded(way)) }
  }
  /// Moves the session to `way`, the way in the phone keeps, as
  /// `RouteMachine` decides: a way already taken is kept, a way being
  /// forgotten is not taken, and with automatic connection off only the
  /// person asking (`explicit`) connects a Mac or an organization.
  func enter(
    _ way: WayIn, address: String, instance: String,
    hosted: (any HostedProductOpening)?, linked: (any LinkedProductOpening)?,
    explicit: Bool = false
  ) async {
    switch way {
    case .organization: guard hosted != nil else { return }
    case .desktop: guard linked != nil else { return }
    case .saved: break
    }
    let offer = Offer(
      way: way, address: address, instance: instance, hosted: hosted, linked: linked,
      explicit: explicit)
    self.offer = offer
    offeredWay = way
    await serially {
      let live = self.connected || self.connectingWay?.names(way) == true
      await self.apply(
        .enter(way, explicit: explicit, automatic: self.automaticConnectionEnabled, live: live),
        offer: offer)
    }
  }
  /// What Connect reaches: the paired Mac or the organization the phone keeps
  /// as its way in, else the saved gateway.
  public var reconnectTarget: String? {
    switch offeredWay {
    case .organization(let organization): return organization.name
    case .desktop(let desktop): return desktop.name
    case .saved, nil: return savedReconnectGatewayAddress
    }
  }
  /// The address Connect dials: the organization's origin, the Mac's
  /// address, or the saved gateway's.
  public var reconnectAddress: String? {
    switch offeredWay {
    case .organization(let organization): return organization.origin
    // A Mac the Nessa account introduced has no address: it is reached through its relay.
    case .desktop(let desktop): return desktop.address.isEmpty ? desktop.relay : desktop.address
    case .saved, nil: return savedReconnectGatewayAddress
    }
  }
  /// Waits until every route event so far, and the connect it started, has run.
  func settled() async {
    await routeOps?.value
    await connecting?.value
  }
  private func serially(_ operation: @escaping @MainActor () async -> Void) async {
    let previous = routeOps
    let next = Task { @MainActor in
      await previous?.value
      await operation()
    }
    routeOps = next
    await next.value
  }
  private func apply(_ event: RouteEvent, offer: Offer? = nil) async {
    var state = routeState
    let effects = RouteMachine.reduce(&state, event)
    routeState = state
    if let way = effects.dropOnly, holds(way) { await dropNow() }
    if effects.dropAll { await dropNow() }
    guard let way = effects.connect, let offer, offer.way.names(way) else { return }
    connectAttempt += 1
    let attempt = connectAttempt
    connectingWay = way
    connecting = Task { @MainActor in
      defer { if self.connectAttempt == attempt { self.connectingWay = nil } }
      guard self.routeState.taken?.names(way) == true else { return }
      switch way {
      case .organization(let organization):
        guard let hosted = offer.hosted else { return }
        await self.connectHosted(organization, instance: offer.instance, products: hosted)
      case .desktop(let desktop):
        guard let linked = offer.linked else { return }
        await self.connectLinked(
          desktop, instance: offer.instance, products: linked,
          stillWanted: {
            self.connectAttempt == attempt && self.routeState.taken?.names(way) == true
          })
      case .saved:
        guard !self.connected else { return }
        if offer.explicit { return await self.reconnectSavedConnection() }
        await self.connect(
          address: offer.address, credential: "", instance: offer.instance,
          restoringSavedProfile: true, automatically: true)
      }
    }
  }
  private func holds(_ way: WayIn) -> Bool {
    switch way {
    case .organization(let organization):
      return hostedOrganization == organization || hostedOrigin == organization.origin
    case .desktop(let desktop):
      return linkedDesktop?.id == desktop.id || linkedDesktopID == desktop.id
    case .saved:
      return false
    }
  }
  private func dropNow() async {
    if originalConnection?.linked != nil { originalConnection = nil }
    let onLinked = profile?.linked != nil
    guard onLinked || linkedDesktop != nil || hostedOrganization != nil else { return }
    if onLinked { profile = nil }
    linkedDesktop = nil
    linkedProducts = nil
    hostedOrganization = nil
    hostedProducts = nil
    if onLinked { await retireConnection(background: false) }
    try? await service.drainLinked()
  }
  public func connect(
    address: String, credential: String, instance: String,
    restoringSavedProfile: Bool = false, automatically: Bool = false
  ) async {
    await connect(
      Profile(address: address, credential: credential, instance: instance),
      restoringSavedProfile: restoringSavedProfile, automatically: automatically)
  }
  private func connect(
    _ requested: Profile, restoringSavedProfile: Bool, automatically: Bool
  ) async {
    let (address, instance) = (requested.address, requested.instance)
    if automatically && !automaticConnectionEnabled {
      await restoreDisconnectedHistory()
      return
    }
    if !automatically {
      setAutomaticConnection(true)
      accessRevoked = false
    }
    recoveryTask?.cancel()
    recoveryTask = nil
    reconnecting = false
    var next = requested
    if profile != next {
      deliveryScopeRevision += 1
      acknowledgedCommands = []
      acknowledgmentOrder = []
      accessRevoked = false
      phoneDeliveries = []
    }
    profile = next
    cancelPreviews()
    generation += 1
    connectionRevision += 1
    let expected = generation
    manualAttempt = expected
    defer {
      if manualAttempt == expected {
        manualAttempt = nil
        busy = false
      }
    }
    busy = true
    connected = false
    acceptedLease = nil
    connectedGatewayID = nil
    lastLinkFailure = nil
    admissionRefused = false
    nativeHistoryReady = false
    nativeCommandReady = false
    nativeOfflineEligible = false
    clearPhoneSharing()
    nativeReadRequested = false
    nativeReadTargets = []
    unavailableNativeIDs = []
    sending = false
    pendingCommands = []
    pendingLoadError = nil
    commandActions = [:]
    checkingCommands = []
    error = nil
    snapshotLease = nil
    conversations = []
    agentProfiles = []
    pinnedChats = []
    pinnedProjects = []
    unreadChats = []
    mutedChats = []
    archivedConversations = []
    reactions = [:]
    replyTargets = [:]
    replyProjections = [:]
    previewViews = [:]
    previewStamps = [:]
    conversationAgents = [:]
    agentThreads = [:]
    deletedIDs = []
    pendingDeletionIDs = []
    views = [:]
    waitingReviews = nil
    readVersions = [:]
    viewCursors = [:]
    unlistedCreations = [:]
    do {
      if phoneSync != nil { await retirementTask?.value }
      _ = try? await phoneStartupTask?.value
      _ = await phoneSetupTask?.value
      await nativeReadTask?.value
      guard generation == expected, foreground, !Task.isCancelled else { return }
      let restored = try await restorePhone(generation: expected)
      guard generation == expected, foreground, !Task.isCancelled else { return }
      if restoringSavedProfile {
        if let connection = restored?.connection {
          next = Profile(
            address: connection.address, credential: connection.credential,
            instance: connection.instance)
          profile = next
        } else if nativeConfigured {
          phoneSyncError = "Phone sync needs setup."
          return
        } else {
          let savedCredential = self.savedCredential()
          if savedCredential.isEmpty { return }
          next = Profile(address: address, credential: savedCredential, instance: instance)
          profile = next
        }
      }
      if let connection = restored?.connection {
        nativeOfflineEligible =
          connection.address.utf8.elementsEqual(next.address.utf8)
          && connection.credential.utf8.elementsEqual(next.credential.utf8)
          && connection.instance.utf8.elementsEqual(next.instance.utf8)
      }
      loadPreferences(next)
      try await hydrate(next, generation: expected)
      guard generation == expected, foreground else { return }
      try await dial(next, generation: expected)
    } catch {
      guard generation == expected else { return }
      if error is CancellationError {
        busy = false
        return
      }
      if error is GatewayAdmissionRefusal {
        admissionRefused = true
        busy = false
        onConnectionStateChanged?()
        return
      }
      if error is RetainedSessionError || error is DesktopLinkFailure {
        lastLinkFailure = DesktopLinking.failure(error)
      }
      if suppressLocalRecovery {
        let isLinkRefused: Bool =
          switch lastLinkFailure {
          case .denied, .introductionRefused: true
          default: false
          }
        if PhoneAccess.revoked(error) || isLinkRefused {
          accessRevoked = true
        }
        self.error = error.localizedDescription
        busy = false
        onConnectionStateChanged?()
        return
      }
      if ConnectionRecovery.retryable(error), recovery != nil {
        manualAttempt = nil
        busy = false
        startRecovery()
      } else {
        if !ConnectionRecovery.retryable(error) {
          conversations = []
          views = [:]
          waitingReviews = nil
          pinnedChats = []
          pinnedProjects = []
          agentProfiles = []
        }
        self.error = error.localizedDescription
      }
      onConnectionStateChanged?()
    }
    if generation == expected { busy = false }
  }
  private func restorePhone(generation expected: Int) async throws -> PhoneSyncStartup? {
    guard let phoneSync else {
      nativeNeedsRestore = false
      return nil
    }
    nativeConfigured = true  // No legacy read while registry absence is unproven.
    let token: UUID
    let task: Task<PhoneSyncStartup?, Error>
    if let existing = phoneStartupTask, let existingToken = phoneStartupToken {
      task = existing
      token = existingToken
    } else {
      token = UUID()
      task = Task { try await phoneSync.startup() }
      phoneStartupTask = task
      phoneStartupToken = token
    }
    defer {
      if phoneStartupToken == token {
        phoneStartupTask = nil
        phoneStartupToken = nil
      }
    }
    do {
      let result = try await task.value
      guard generation == expected, foreground, !Task.isCancelled else { throw CancellationError() }
      phoneProfile = result?.snapshot
      nativeConfigured = result != nil
      nativeNeedsRestore = false
      phoneSyncError = nil
      phoneSyncFailure = nil
      return result
    } catch {
      guard generation == expected, foreground, !Task.isCancelled else { throw CancellationError() }
      nativeHistoryReady = false
      nativeCommandReady = false
      phoneSyncError = "Phone sync needs attention."
      phoneSyncFailure = error
      // Passive recovery metadata never enables history or a legacy fallback.
      if let registry = try? await phoneSync.savedProfiles() {
        guard generation == expected, foreground else { throw CancellationError() }
        phoneProfile = try PhoneProfileSnapshot(
          registry: registry, local: nil,
          nativeStatus: nil, source: nil)
        nativeNeedsRestore = false
        return nil
      }
      throw error
    }
  }

  private func loadNativeDisplay(
    _ targets: Set<String> = [], admittedSetup: UUID? = nil
  ) async {
    guard !phoneSetupBusy || (admittedSetup != nil && admittedSetup == phoneSetupToken),
      let phoneSync, nativeReceiverBound,
      acceptedLease != nil || nativeOfflineEligible
    else { return }
    nativeReadTargets.formUnion(targets)
    nativeReadRequested = true
    if let task = nativeReadTask {
      await task.value
      return
    }
    let expected = generation
    let token = UUID()
    nativeReadToken = token
    let task = Task { [weak self] in
      guard let self else { return }
      defer {
        if self.nativeReadToken == token {
          self.nativeReadTask = nil
          self.nativeReadToken = nil
        }
      }
      while self.generation == expected, self.nativeReadRequested, self.foreground {
        let ids = Array(self.nativeReadTargets.sorted().prefix(20))
        self.nativeReadTargets.subtract(ids)
        self.nativeReadRequested = !self.nativeReadTargets.isEmpty
        let epoch = UUID()
        do {
          let result = try await phoneSync.display(
            on: self.acceptedLease,
            conversations: ids, revision: epoch)
          guard self.generation == expected, self.foreground else { return }
          self.phoneProfile = result.snapshot
          self.phoneSyncFailure = result.refreshFailure
          self.nativeCommandReady = result.commandReady(on: self.acceptedLease)
          self.phoneSyncError =
            self.nativeCommandReady ? nil : "Showing saved chats; sync unavailable."
          self.nativeHistoryReady = true
          // Access withdrawal removes display owners, not the conversation's identity or preferences.
          for id in result.snapshot.nativeRefresh?.read?.withdrawn ?? [] {
            self.withdrawNativeDisplay(id)
          }
          let deleted = Set(
            result.catalogue.pages.flatMap {
              $0.entries.filter(\.deleted).map { $0.key.id }
            })
          for id in deleted {
            guard self.generation == expected, self.foreground else { return }
            await self.removeDeletedConversation(id, identifier: id)
          }
          guard self.generation == expected, self.foreground else { return }
          _ = self.applyList(result.catalogue.list)
          for (id, read) in result.transcripts {
            guard !self.deletedIDs.contains(id), !self.pendingDeletionIDs.contains(id) else {
              continue
            }
            switch read {
            case .available(let captured):
              if case .available(let value) = captured.value.view {
                self.unavailableNativeIDs.remove(id)
                self.apply(value.display, to: id)
              }
            case .failed(let failure):
              self.phoneSyncFailure = failure
              self.unavailableNativeIDs.insert(id)
              self.views.removeValue(forKey: id)
              self.previewViews.removeValue(forKey: id)
              self.previewStamps.removeValue(forKey: id)
              self.replyProjections.removeValue(forKey: id)
              self.phoneSyncError = "Conversation unavailable."
            }
          }
        } catch {
          guard self.generation == expected, self.foreground else { return }
          if let failure = error as? PhoneSyncRuntimeFailure, let snapshot = failure.snapshot {
            self.phoneProfile = snapshot
          }
          self.nativeHistoryReady = false
          self.nativeCommandReady = false
          self.phoneSyncFailure = error
          self.conversations = []
          self.views = [:]
          self.waitingReviews = nil
          self.previewViews = [:]
          self.previewStamps = [:]
          self.replyProjections = [:]
          self.phoneSyncError = "Phone sync unavailable."
          if self.phoneProfile?.profile.phase == .retired {
            let obsolete = self.acceptedLease
            self.acceptedLease = nil
            self.connected = false
            await self.service.retire(obsolete)
          }
          return
        }
      }
    }
    nativeReadTask = task
    await task.value
  }

  private func withdrawNativeDisplay(_ id: String) {
    cancelPreviews(id)
    readVersions[id, default: 0] += 1
    viewCursors.removeValue(forKey: id)
    unlistedCreations.removeValue(forKey: id)
    conversations.removeAll { $0.id == id }
    views.removeValue(forKey: id)
    previewViews.removeValue(forKey: id)
    previewStamps.removeValue(forKey: id)
    replyProjections.removeValue(forKey: id)
    unavailableNativeIDs.insert(id)
  }

  private func validateNativeCommand(_ id: String?, generation expected: Int) async -> Bool {
    if phoneChat != nil { return generation == expected && connected && !accessRevoked }
    guard nativeConfigured else { return generation == expected && connected }
    guard !phoneSetupBusy, acceptedLease != nil, nativeReceiverBound else { return false }
    await loadNativeDisplay(id.map { [$0] } ?? [])
    return generation == expected && foreground && connected && acceptedLease != nil
      && nativeCommandReady && (id.map { !unavailableNativeIDs.contains($0) } ?? true)
  }

  private func hydrate(_ profile: Profile, generation expected: Int) async throws {
    if nativeConfigured && phoneChat == nil {
      if nativeReceiverBound { await loadNativeDisplay() }
      return
    }
    guard let snapshots else { return }
    let (lease, saved) = try await snapshots.prepare(cacheScope(profile))
    guard generation == expected, !Task.isCancelled else { throw CancellationError() }
    snapshotLease = lease
    if let saved {
      conversations = saved.list?.conversations ?? []
      listComplete = saved.list?.complete ?? true
      views = saved.views
      agentProfiles = saved.agents
    }
  }
  private func preferenceScope(
    _ profile: Profile, gatewayID explicitGatewayID: String? = nil
  ) -> GatewayPreferenceScope {
    switch profile.linked {
    case .desktop(let id):
      let knownGatewayID =
        explicitGatewayID ?? (linkedDesktop?.id == id ? linkedDesktop?.gatewayID : nil)
      return GatewayPreferenceScope.resolve(
        gatewayID: knownGatewayID,
        linkedDesktopID: id,
        address: profile.address,
        instance: profile.instance)
    case .organization, nil:
      return .legacy(address: profile.address, instance: profile.instance)
    }
  }
  private func hasSavedPlainAddressConnection(address: String, instance: String) -> Bool {
    guard !address.isEmpty else { return false }
    if let original = originalConnection, original.linked == nil,
      original.address == address, original.instance == instance
    {
      return true
    }
    if let saved = phoneProfile?.profile,
      saved.productAddress == address, saved.instance == instance
    {
      return true
    }
    if let saved = preferences.mapping(forKey: Self.savedConnectionKey),
      saved["address"] == address, saved["instance"] == instance
    {
      return true
    }
    return false
  }
  private func loadPreferences(_ profile: Profile, gatewayID explicitGatewayID: String? = nil) {
    let scope = preferenceScope(profile, gatewayID: explicitGatewayID)
    if case .desktop(let id) = profile.linked, let gatewayID = scope.gatewayID {
      let keepLegacy = hasSavedPlainAddressConnection(
        address: profile.address, instance: profile.instance)
      GatewayPreferenceScope.migrateLegacyBucket(
        address: profile.address,
        instance: profile.instance,
        toGatewayID: gatewayID,
        in: preferences,
        deleteLegacy: !keepLegacy)
      GatewayPreferenceScope.migrateLinkedDesktopBucket(
        id: id,
        toGatewayID: gatewayID,
        in: preferences)
    }
    currentPreferenceScope = scope
    drafts.open(scope.draftKey)
    startHabits.open(scope.startKey)
    pinKey = scope.pinKey
    pinnedProjectsKey = scope.pinnedProjectsKey
    threadKey = scope.threadKey
    identityKey = scope.identityKey
    conversationAgents = preferences.mapping(forKey: identityKey) ?? [:]
    reactionKey = scope.reactionKey
    reactions = preferences.mapping(forKey: reactionKey) ?? [:]
    replyKey = scope.replyKey
    replyTargets = preferences.mapping(forKey: replyKey) ?? [:]
    statusKey = scope.statusKey
    unreadChats = preferences.strings(forKey: scope.unreadKey) ?? []
    mutedChats = preferences.strings(forKey: scope.mutedKey) ?? []
    archivedConversations = []
    previewViews = [:]
    previewStamps = [:]
    let savedPins = preferences.strings(forKey: pinKey) ?? []
    pinnedChats = NessaPinPolicy.normalize(savedPins)
    preferences.save(pinnedChats, forKey: pinKey)
    pinnedProjects = preferences.strings(forKey: pinnedProjectsKey) ?? []
    agentThreads = preferences.mapping(forKey: threadKey) ?? [:]
  }
  private func dial(_ profile: Profile, generation expected: Int) async throws {
    await retirementTask?.value
    guard generation == expected, foreground, !Task.isCancelled else { throw CancellationError() }
    if nativeNeedsRestore {
      let saved = try await restorePhone(generation: expected)
      if let connection = saved?.connection {
        guard connection.address.utf8.elementsEqual(profile.address.utf8),
          connection.credential.utf8.elementsEqual(profile.credential.utf8),
          connection.instance.utf8.elementsEqual(profile.instance.utf8)
        else { throw PhoneProfileCoordinationRefusal.accountChanged }
        nativeOfflineEligible = true
      }
      if nativeReceiverBound && phoneChat == nil { await loadNativeDisplay() }
    }
    if snapshotLease == nil && !nativeConfigured {
      try await hydrate(profile, generation: expected)
    }
    guard generation == expected, foreground, !Task.isCancelled else { throw CancellationError() }
    var receipt: GatewayConnectionLease?
    do {
      if case .desktop(let linked) = profile.linked {
        guard let desktop = linkedDesktop, desktop.id == linked, let products = linkedProducts
        else { throw NessaGatewayError.disconnected }
        let exchange = try await products.open(desktop, instance: profile.instance)
        receipt = try await service.connectLinked(exchange, scope: cacheScope(profile))
      } else if case .organization(let origin) = profile.linked {
        guard let organization = hostedOrganization, organization.origin == origin,
          let products = hostedProducts
        else { throw NessaGatewayError.disconnected }
        let exchange = try await products.open(organization, instance: profile.instance)
        receipt = try await service.connectLinked(exchange, scope: cacheScope(profile))
      } else {
        receipt = try await service.connect(
          address: profile.address, credential: profile.credential, instance: profile.instance)
      }
      guard generation == expected, foreground, !Task.isCancelled else { throw CancellationError() }
      acceptedLease = receipt
      let needsSessionIdentity: Bool
      if admit != nil {
        needsSessionIdentity = true
      } else if case .desktop = profile.linked {
        needsSessionIdentity = true
      } else {
        needsSessionIdentity = false
      }
      let learnedGatewayID: String?
      if needsSessionIdentity, let receipt,
        let session = try? await service.authenticatedSession(for: receipt)
      {
        guard generation == expected, foreground, !Task.isCancelled else {
          throw CancellationError()
        }
        let learned = session.snapshot.identity.gatewayID
        learnedGatewayID = learned.isEmpty ? nil : learned
      } else {
        learnedGatewayID = nil
      }
      if let admit, let learnedGatewayID {
        let admitted = await admit(learnedGatewayID)
        guard generation == expected, foreground, !Task.isCancelled else {
          throw CancellationError()
        }
        guard admitted else {
          throw GatewayAdmissionRefusal.duplicate
        }
      }
      if let learnedGatewayID {
        connectedGatewayID = learnedGatewayID
        if case .desktop(let id) = profile.linked {
          if let desktop = linkedDesktop, desktop.id == id, desktop.gatewayID != learnedGatewayID {
            linkedDesktop = desktop.binding(gatewayID: learnedGatewayID)
          }
          if let currentOffer = offer, case .desktop(let offered) = currentOffer.way,
            offered.id == id, offered.gatewayID != learnedGatewayID
          {
            let updated = offered.binding(gatewayID: learnedGatewayID)
            offer = Offer(
              way: .desktop(updated), address: currentOffer.address,
              instance: currentOffer.instance, hosted: currentOffer.hosted,
              linked: currentOffer.linked, explicit: currentOffer.explicit)
            offeredWay = .desktop(updated)
          }
          if preferenceScope(profile, gatewayID: learnedGatewayID) != currentPreferenceScope {
            loadPreferences(profile, gatewayID: learnedGatewayID)
          }
        }
      }
      let agents = try await service.agents()
      guard generation == expected, !Task.isCancelled else { throw CancellationError() }
      agentProfiles = agents
      // Channels only arrange the chats; a gateway that cannot list them still connects.
      let listed = (try? await service.channels()) ?? []
      guard generation == expected, !Task.isCancelled else { throw CancellationError() }
      channels = listed
      try await refreshList()
      guard generation == expected, foreground, !Task.isCancelled else { throw CancellationError() }
      if let receipt, acceptedLease != receipt { throw PhoneProfileCoordinationRefusal.retired }
      do {
        let pending = try await service.pendingCommands()
        guard generation == expected, foreground, !Task.isCancelled else {
          throw CancellationError()
        }
        pendingCommands = pending
        pendingLoadError = nil
      } catch {
        guard generation == expected, foreground, !Task.isCancelled else {
          throw CancellationError()
        }
        pendingLoadError = error.localizedDescription
      }
      let lease = snapshotLease
      if let lease { await snapshots?.recordAgents(agents, lease: lease) }
      guard generation == expected, foreground, !Task.isCancelled else { throw CancellationError() }
      // A linked Mac has no credential of its own to keep.
      if !nativeConfigured && profile.linked == nil {
        try credentials.save(profile.credential)
        preferences.save(
          ["address": profile.address, "instance": profile.instance],
          forKey: Self.savedConnectionKey)
      }
      originalConnection = profile
      connected = true
      if let phoneChat {
        do {
          let scope = cacheScope(profile)
          await phoneChat.activate(scope)
          let recovered = try await phoneChat.recover(scope: scope)
          let deliveries = try await phoneChat.list(scope: scope)
          guard generation == expected else { throw CancellationError() }
          phoneDeliveries = deliveries
          noteRevokedDeliveries(recovered)
        } catch {
          if generation == expected { self.error = "Saved sends could not be read." }
        }
      }
      await refreshPhoneShareIntents(generation: expected)
      guard generation == expected, foreground, !Task.isCancelled else { throw CancellationError() }
      connectionRevision += 1
      onConnectionStateChanged?()
    } catch {
      if generation == expected { acceptedLease = nil }
      await service.retire(receipt)
      throw error
    }
  }
  /// Actual background changes foreground authority; local Disconnect does not.
  public func suspendConnection() async { await retireConnection(background: true) }
  private func retireConnection(background: Bool) async {
    if background {
      foreground = false
      linkWait.end()
    }
    let capturedLease = acceptedLease
    let setup = phoneSetupTask
    let startup = phoneStartupTask
    let read = nativeReadTask
    let deletes = Array(deletionDrains.values)
    clearPhoneSharing()
    acceptedLease = nil
    connectedGatewayID = nil
    nativeHistoryReady = false
    nativeCommandReady = false
    nativeNeedsRestore = true
    nativeReadRequested = false
    nativeReadTargets = []
    cancelPreviews()
    generation += 1
    let expected = generation
    connectionRevision += 1
    recoveryTask?.cancel()
    recoveryTask = nil
    manualAttempt = nil
    reconnecting = false
    connected = false
    busy = false
    sending = false
    commandActions = [:]
    checkingCommands = []
    onConnectionStateChanged?()
    let service = service
    let phoneSync = phoneSync
    let onConnectionRetired = onConnectionRetired
    let prior = retirementTask
    let retirement = Task { [weak self] in
      await prior?.value
      async let product: Void =
        capturedLease != nil ? service.retire(capturedLease) : service.disconnect()
      do { try await phoneSync?.suspend() } catch {
        if let self, self.generation == expected {
          self.phoneSyncFailure = error
          self.phoneSyncError = "Phone sync could not close."
        }
      }
      await product
      if self == nil || self?.generation == expected {
        await onConnectionRetired?()
      }
      _ = try? await startup?.value
      await read?.value
      _ = await setup?.value
      for task in deletes { await task.value }
    }
    retirementTask = retirement
    await retirement.value
    let snapshots = snapshots
    Task { await snapshots?.flush() }
  }
  public func resumeConnection() {
    markForeground()
    if automaticConnectionEnabled && !connected { startRecovery() }
  }
  /// Restores foreground eligibility before mounting a previously suspended store.
  func markForeground() {
    if !foreground, !connected { linkWait.begin() }
    foreground = true
  }
  private func startRecovery() {
    guard !accessRevoked, automaticConnectionEnabled, !phoneSetupBusy, let recovery, let profile,
      foreground,
      recoveryTask == nil,
      manualAttempt == nil
    else { return }
    let expected = generation
    reconnecting = true
    recoveryTask = Task { [weak self] in
      defer {
        if let self, self.generation == expected {
          self.recoveryTask = nil
          self.reconnecting = false
        }
      }
      do {
        try await recovery.run { [weak self] in
          guard let self else { throw CancellationError() }
          try await self.dial(profile, generation: expected)
        }
      } catch {
        guard let self, self.generation == expected, !(error is CancellationError) else { return }
        self.error = error.localizedDescription
      }
    }
  }
  private func connectionLost(_ error: Error, generation expected: Int) {
    guard generation == expected else { return }
    if suppressLocalRecovery {
      let revoked = phoneChat != nil && PhoneAccess.revoked(error)
      if revoked {
        accessRevoked = true
      }
      if connected {
        cancelPreviews()
        connected = false
        clearPhoneSharing()
        acceptedLease = nil
        nativeCommandReady = false
        busy = false
        sending = false
        commandActions = [:]
        checkingCommands = []
        if manualAttempt == expected { manualAttempt = nil }
        unlistedCreations = [:]
        generation += 1
        connectionRevision += 1
      }
      let failure: DesktopLinkFailure =
        if error is RetainedSessionError || error is DesktopLinkFailure {
          DesktopLinking.failure(error)
        } else {
          .other(error.localizedDescription)
        }
      lastLinkFailure = failure
      self.error = error.localizedDescription
      onConnectionStateChanged?()
      onManagedConnectionLost?(failure, revoked)
      return
    }
    if phoneChat != nil && PhoneAccess.revoked(error) {
      accessRevoked = true
      setAutomaticConnection(false)
      connected = false
      acceptedLease = nil
      self.error = error.localizedDescription
      onConnectionStateChanged?()
      return
    }
    if ConnectionRecovery.retryable(error) {
      if connected {
        cancelPreviews()
        connected = false
        clearPhoneSharing()
        acceptedLease = nil
        nativeCommandReady = false
        busy = false
        sending = false
        commandActions = [:]
        checkingCommands = []
        if manualAttempt == expected { manualAttempt = nil }
        unlistedCreations = [:]
        generation += 1
        connectionRevision += 1
      }
      onConnectionStateChanged?()
      if recovery != nil {
        startRecovery()
        return
      }
    }
    self.error = error.localizedDescription
    onConnectionStateChanged?()
  }
  private func cache(_ update: ConversationUpdate) async {
    if phoneChat != nil || !nativeConfigured, let snapshotLease {
      await snapshots?.record(update, lease: snapshotLease)
    }
  }
  public func refreshList() async throws {
    if phoneChat == nil && !automaticConnectionEnabled && !connected {
      await loadPassiveNativeDisplay()
      return
    }
    if phoneChat == nil && nativeConfigured {
      if nativeReceiverBound { await loadNativeDisplay() }
      return
    }
    let currentGeneration = generation
    listVersion += 1
    let version = listVersion
    do {
      let result = try await service.list()
      guard currentGeneration == generation, !Task.isCancelled, version == listVersion else {
        return
      }
      await cache(.list(applyList(result)))
    } catch {
      guard currentGeneration == generation, !Task.isCancelled, version == listVersion else {
        return
      }
      throw error
    }
  }
  private func applyList(_ result: NessaConversationList) -> NessaConversationList {
    let observed = Set(result.conversations.map(\.id))
    unlistedCreations = unlistedCreations.filter { !observed.contains($0.key) }
    var visible =
      phoneChat == nil
      ? result.conversations.filter { !deletedIDs.contains($0.id) }
      : PhoneProductChat.visible(result, hiding: deletedIDs)
    visible += unlistedCreations.values
    // The feed lists only unarchived chats: one it lists is no longer archived, and the
    // archived rows read for the Archived list stay beside it.
    if archivedConversations.contains(where: { observed.contains($0.id) }) {
      archivedConversations.removeAll { observed.contains($0.id) }
    }
    visible += archivedConversations.filter { row in
      !deletedIDs.contains(row.id) && !visible.contains { $0.id == row.id }
    }
    if !unlistedCreations.isEmpty { visible.sort { $0.updatedAtMs > $1.updatedAtMs } }
    if conversations != visible { conversations = visible }
    if listComplete != result.complete { listComplete = result.complete }
    return NessaConversationList(conversations: visible, complete: result.complete)
  }
  public func refresh(_ id: String) async {
    if phoneChat == nil && !automaticConnectionEnabled && !connected {
      await loadPassiveNativeDisplay([id])
      return
    }
    if phoneChat == nil && nativeConfigured {
      guard nativeReceiverBound, !deletedIDs.contains(id), !pendingDeletionIDs.contains(id) else {
        return
      }
      await loadNativeDisplay([id])
      return
    }
    guard connected, !deletedIDs.contains(id), !pendingDeletionIDs.contains(id) else { return }
    let currentGeneration = generation
    let version = (readVersions[id] ?? 0) + 1
    readVersions[id] = version
    do {
      let result = try await service.read(id)
      guard currentGeneration == generation, !Task.isCancelled, !pendingDeletionIDs.contains(id),
        readVersions[id] == version
      else {
        return
      }
      apply(result, to: id)
      let cursor = try ConversationCursor(incarnation: "snapshot", position: "0")
      await cache(.view(cursor, result))
    } catch {
      guard currentGeneration == generation, !Task.isCancelled, readVersions[id] == version else {
        return
      }
      connectionLost(error, generation: currentGeneration)
    }
  }
  private func apply(_ result: NessaConversationView, to id: String) {
    if views[id] != result {
      replyProjections.removeValue(forKey: id)
      views[id] = result
    }
    let updatedUnread = unreadChats.filter { $0 != id && $0 != result.runtime?.agent }
    if updatedUnread != unreadChats {
      unreadChats = updatedUnread
      saveStatus()
    }
    if let agent = result.runtime?.agent {
      if conversationAgents[id] != agent {
        conversationAgents[id] = agent
        preferences.save(conversationAgents, forKey: identityKey)
      }
      if agentThreads[agent] != id {
        agentThreads[agent] = id
        preferences.save(agentThreads, forKey: threadKey)
      }
    }
  }
  public func watchInbox() async {
    if phoneChat == nil && !automaticConnectionEnabled && !connected {
      await loadPassiveNativeDisplay()
      return
    }
    guard phoneChat == nil || connected else { return }
    await watch(nil)
  }
  /// Follows the connection's waiting-review announcements. Each one shows at once; then
  /// the chats whose view here does not match it are read quietly: one with an announced
  /// review the view lacks, so its card can show what it asks, and one whose view holds a
  /// review the announcement leaves out, which may have been answered elsewhere. The next
  /// announcement replaces the reads not yet started, and a review already read for is read
  /// for again only once its chat changes, so a chat that cannot be read is not retried on
  /// every announcement. Over the native link chats are not read this way, so its rows show
  /// without cards.
  public func watchReviews() async {
    let expected = generation
    guard connected else { return }
    let announced = await service.waitingReviews()
    // A newer run may have started meanwhile: it owns the announcements now.
    guard generation == expected, !Task.isCancelled else { return }
    guard let stream = announced else {
      reviewsRead = true
      return
    }
    let watch = UUID()
    reviewWatch = watch
    reviewReadsTried = []
    var reads: Task<Void, Never>?
    // Ends the reads not yet started; one under way finishes and shows what it read.
    defer { if reviewWatch == watch { reviewAnnouncements += 1 } }
    for await reviews in stream {
      guard generation == expected, reviewWatch == watch, !Task.isCancelled else { return }
      waitingReviews = reviews
      reviewAnnouncements += 1
      let announcement = reviewAnnouncements
      // Each chat to read once, with the reviews it is read for.
      var chats: [(id: String, keys: [String])] = []
      // A review is read for once per change of its chat, so one that fails is not read
      // on every announcement, yet a chat that moves on (answered elsewhere, say) is.
      func read(_ id: String, for review: String) {
        let changed = conversations.first { $0.id == id }?.updatedAtMs ?? 0
        let key = review + " at \(changed)"
        guard !reviewReadsTried.contains(key) else { return }
        if let index = chats.firstIndex(where: { $0.id == id }) {
          chats[index].keys.append(key)
        } else {
          chats.append((id, [key]))
        }
      }
      for review in reviews.reviews
      where views[review.conversationId]?.permissions.contains(where: review.matches) != true {
        read(review.conversationId, for: "announced " + review.key)
      }
      for (id, view) in views.sorted(by: { $0.key < $1.key }) {
        for permission in view.permissions
        where !reviews.reviews.contains(where: { $0.matches(permission) }) {
          read(id, for: "left out " + WaitingReviews.Review.key(id, permission))
        }
      }
      reads = Task { [weak self, reads, chats] in
        // One read at a time: the last announcement's reads go first.
        await reads?.value
        for chat in chats {
          guard let self, self.reviewWatch == watch, self.reviewAnnouncements == announcement
          else { return }
          // Counted as tried only once the read starts, so one a newer announcement
          // replaced before it began is still read for then.
          self.reviewReadsTried.formUnion(chat.keys)
          await self.readWaiting(chat.id, generation: expected)
        }
        guard let self, self.reviewWatch == watch, self.reviewAnnouncements == announcement
        else { return }
        self.reviewsRead = true
      }
    }
    // The connection ended: what it announced no longer holds.
    if generation == expected, reviewWatch == watch, !Task.isCancelled {
      waitingReviews = nil
      reviewsRead = true
    }
  }
  /// Reads a chat only so its waiting reviews show as they are. Unlike opening it, this
  /// leaves the chat unread, gives way to any other read of it, and a chat that cannot be
  /// read just shows as it was: the person did not ask for it, so a failure is not theirs
  /// to see.
  private func readWaiting(_ id: String, generation expected: Int) async {
    guard connected, phoneChat != nil || !nativeConfigured, !deletedIDs.contains(id),
      !pendingDeletionIDs.contains(id)
    else { return }
    let version = readVersions[id] ?? 0
    guard let view = try? await service.read(id), generation == expected,
      (readVersions[id] ?? 0) == version, !pendingDeletionIDs.contains(id),
      !deletedIDs.contains(id)
    else { return }
    if views[id] != view {
      replyProjections.removeValue(forKey: id)
      views[id] = view
    }
  }
  public func watchConversation(_ id: String) async {
    if phoneChat == nil && !automaticConnectionEnabled && !connected {
      await loadPassiveNativeDisplay([id])
      return
    }
    guard phoneChat == nil || connected else { return }
    await watch(id)
  }
  private func shownPlace(_ id: String) -> ConversationCursor? {
    if let cursor = viewCursors[id] { return cursor }
    return views[id] == nil ? nil : ConversationCursor.restored
  }
  private func watch(_ id: String?) async {
    let expectedGeneration = generation
    guard connected else { return }
    do {
      try await service.watch(id, after: id.flatMap(shownPlace)) { [weak self] update in
        try await self?.receive(update, in: id, generation: expectedGeneration)
      }
    } catch is CancellationError {
      return
    } catch {
      guard generation == expectedGeneration, !Task.isCancelled else { return }
      connectionLost(error, generation: expectedGeneration)
    }
  }
  private func receive(_ update: ConversationUpdate, in id: String?, generation expected: Int)
    async throws
  {
    guard generation == expected, !Task.isCancelled else { throw CancellationError() }
    if nativeConfigured && phoneChat == nil {
      if case .view(let cursor, let view) = update {
        viewCursors[view.conversationId] = cursor
      }
      if nativeReceiverBound { await loadNativeDisplay(id.map { [$0] } ?? []) }
      return
    }
    var accepted = update
    switch update {
    case .list(let list):
      listVersion += 1
      accepted = .list(applyList(list))
    case .view(let cursor, let view):
      guard !deletedIDs.contains(view.conversationId),
        !pendingDeletionIDs.contains(view.conversationId)
      else { return }
      viewCursors[view.conversationId] = cursor
      readVersions[view.conversationId, default: 0] += 1
      apply(view, to: view.conversationId)
    }
    await cache(accepted)
  }
  /// Whether a new chat can be made now; every New chat control is enabled by this alone.
  public var canCreateChat: Bool {
    connected && conversationAuthorityReady && !busy && pendingLoadError == nil
      && pendingCreations.isEmpty
  }
  /// Starts a chat, in `channel` when one is named (nil is in none).
  /// `conversationID` lets a caller show the chat before the gateway has made it. With a
  /// `report`, a failure is told there instead of in the connection alert.
  public func create(
    agent: String? = nil, channel: String? = nil,
    conversationID: String = UUID().uuidString.lowercased(), report: SendFailureReport? = nil
  ) async -> String? {
    await create(
      WorkStart(project: channel, agent: agent), conversationID: conversationID, report: report)
  }
  /// Makes the chat `start` describes, under an id the caller may already show it by.
  public func create(
    _ start: WorkStart, conversationID: String = UUID().uuidString.lowercased(),
    report: SendFailureReport? = nil
  ) async -> String? {
    let agent = start.agent
    let channel = start.project
    guard canCreateChat else { return nil }
    let currentGeneration = generation
    let originalProfile = profile
    busy = true
    defer { if generation == currentGeneration { busy = false } }
    guard await validateNativeCommand(nil, generation: currentGeneration) else { return nil }
    do {
      let profile =
        agentProfiles.first { $0.id == agent }
        ?? (agent == nil && agentProfiles.count == 1 ? agentProfiles.first : nil)
      let intent = PreparedConversationCommand.Creation(
        requestID: UUID().uuidString.lowercased(),
        conversationID: conversationID, agent: agent,
        model: start.model ?? profile?.phoneModel, channelID: channel, freedom: start.freedom,
        base: start.base)
      let id: String
      do { id = try await service.create(intent) } catch {
        if let failure = error as? CommandDeliveryFailure, let accepted = failure.acknowledgment,
          self.profile == originalProfile, failure.command == .create(intent),
          accepted.validates(failure.command)
        {
          recordAcknowledgment(failure.command.requestID)
        }
        throw error
      }
      guard generation == currentGeneration, !Task.isCancelled else { return nil }
      listVersion += 1
      replyProjections.removeValue(forKey: id)
      if nativeConfigured && phoneChat == nil {
        // Creation belongs to the owner. Only an actual native transcript establishes phone access.
        unavailableNativeIDs.insert(id)
      } else {
        views[id] = NessaConversationView(
          conversationId: id, messages: [], permissions: [],
          truncated: false, interactionViewError: nil,
          runtime: agent.map { NessaRuntime(agent: $0) })
      }
      if !conversations.contains(where: { $0.id == id }) {
        let row = NessaConversation(
          conversationId: id, title: nil, preview: nil,
          updatedAtMs: Date().timeIntervalSince1970 * 1000, running: false, channelId: channel)
        unlistedCreations[id] = row
        conversations.insert(row, at: 0)
      }
      if let agent {
        agentThreads[agent] = id
        unreadChats.removeAll { $0 == agent }
        saveStatus()
        preferences.save(agentThreads, forKey: threadKey)
      }
      Task { [weak self] in
        guard let self, self.generation == currentGeneration else { return }
        do { try await self.refreshList() } catch {
          if self.generation == currentGeneration { self.error = error.localizedDescription }
        }
      }
      return id
    } catch {
      if generation == currentGeneration { fail(error.localizedDescription, report) }
      if generation == currentGeneration { await refreshPendingCommands() }
      return nil
    }
  }
  /// Sends a message again under the same identity, so one that may already have landed can't
  /// land twice: the phone outbox's record for it, or the command journal's pending entry, is
  /// settled first, and only a send with neither goes out again.
  public func retrySend(
    _ text: String, attachments: [DraftAttachment], reply: MessageReply?, to id: String,
    identity: MessageCommandIdentity, report: SendFailureReport
  ) async -> Bool {
    let requestID = identity.requestID
    if let phoneChat, let profile, connected, !accessRevoked {
      let scope = cacheScope(profile)
      let expected = generation
      await phoneChat.activate(scope)
      // Unreadable, the record is treated as absent: a send under the same identity then
      // reconciles a saved record rather than sending it again.
      let saved = (try? await phoneChat.list(scope: scope))?.first { $0.commandID == requestID }
      guard generation == expected, self.profile == profile else { return false }
      if let saved {
        var outcome = saved.outcome
        if outcome.admitsRetry || outcome == .draft {
          do {
            outcome = try await phoneChat.retry(requestID, scope: scope).outcome
          } catch {
            if generation == expected { fail(error.localizedDescription, report) }
            return false
          }
          guard generation == expected, self.profile == profile else { return false }
          phoneDeliveries = (try? await phoneChat.list(scope: scope)) ?? phoneDeliveries
        }
        switch outcome {
        case .accepted, .running, .done, .unknown:
          recordAcknowledgment(requestID)
          await refresh(id)
          return true
        case .failed(let code):
          report.refused = true
          fail(
            PhoneAccess.revoked(code)
              ? "This phone’s access was revoked." : "Your Mac didn’t take this message.", report)
          return false
        case .draft:
          return false
        }
      }
    } else if pendingCommands.contains(where: { $0.requestID == requestID }) {
      _ = await recoverCommand(requestID, retry: true, report: report)
      return acknowledgedCommands.contains(requestID)
    }
    return await send(
      text, attachments: attachments, reply: reply, to: id, identity: identity, report: report)
  }
  /// The gateway answered the command with a refusal, which holds for its request id forever.
  private static func refused(_ error: any Error) -> Bool {
    let error = (error as? CommandDeliveryFailure)?.underlying ?? error
    if error is GatewayProductRejection { return true }
    switch error as? NessaGatewayError {
    case .rejected, .revoked, .conversationNotFound, .imageInputUnsupported, .modelUnavailable,
      .agentNotConfigured:
      return true
    default:
      return false
    }
  }
  /// Tells a failure under the message it belongs to when the caller shows one, else in the
  /// connection alert.
  private func fail(_ words: String, _ report: SendFailureReport?) {
    if let report { report.words = words } else { error = words }
  }
  public func stopTurn(_ executionID: String, in conversationID: String) async {
    guard let phoneChat, let profile, connected, !accessRevoked else { return }
    let scope = cacheScope(profile)
    let expectedGeneration = generation
    await phoneChat.activate(scope)
    do {
      let outcome = try await phoneChat.stop(
        conversationID: conversationID, executionID: executionID, scope: scope)
      guard generation == expectedGeneration, self.profile == profile else { return }
      if case .failed(let code) = outcome, PhoneAccess.revoked(code) {
        accessRevoked = true
        setAutomaticConnection(false)
        error = "This phone’s access was revoked."
      }
    } catch {
      if generation == expectedGeneration, self.profile == profile {
        self.error = error.localizedDescription
      }
    }
  }
  public func retryPhoneDelivery(_ commandID: String) async {
    guard let phoneChat, let profile, connected, !accessRevoked else { return }
    let scope = cacheScope(profile)
    let expectedGeneration = generation
    await phoneChat.activate(scope)
    do {
      let view = try await phoneChat.retry(commandID, scope: scope)
      let deliveries = try await phoneChat.list(scope: scope)
      guard generation == expectedGeneration, self.profile == profile else { return }
      phoneDeliveries = deliveries
      noteRevokedDeliveries([view])
    } catch {
      if generation == expectedGeneration, self.profile == profile {
        self.error = error.localizedDescription
      }
    }
  }
  /// Where this profile's saved chats and sends live. A linked Mac is named
  /// by its pairing, so pairing again starts a fresh cache.
  private func cacheScope(_ profile: Profile) -> PhoneCacheScope {
    PhoneCacheScope(
      address: profile.address,
      credential: profile.linked.map { route in
        switch route {
        case .desktop(let id): "linked-desktop:" + id.uuidString.lowercased()
        case .organization(let origin): "hosted-organization:" + origin
        }
      } ?? profile.credential,
      instance: profile.instance)
  }

  private func noteRevokedDeliveries(_ current: [PhoneOutboxView]) {
    let revoked = current.contains { view in
      if case .failed(let code) = view.outcome { return PhoneAccess.revoked(code) }
      return false
    }
    if revoked {
      accessRevoked = true
      setAutomaticConnection(false)
      error = "This phone’s access was revoked."
    }
  }
  private func deliverThroughOutbox(
    _ text: String, attachments: [DraftAttachment], reply: MessageReply?, to id: String,
    identity: MessageCommandIdentity, generation currentGeneration: Int,
    profile currentProfile: Profile?,
    chat: PhoneProductChat, report: SendFailureReport?
  ) async -> Bool {
    let contextual = reply?.contextualizing(text) ?? text
    let scope = currentProfile.map { cacheScope($0) }
    guard generation == currentGeneration else { return false }
    if let scope { await chat.activate(scope) }
    do {
      let view = try await chat.deliver(
        text: contextual, attachments: attachments, conversationID: id, identity: identity,
        scope: scope)
      let kept: Bool
      switch view.outcome {
      case .failed, .draft: kept = false
      case .accepted, .running, .done, .unknown: kept = true
      }
      guard generation == currentGeneration else { return kept }
      let deliveries = try? await chat.list(scope: scope)
      guard generation == currentGeneration else { return kept }
      phoneDeliveries = deliveries ?? phoneDeliveries
      noteRevokedDeliveries([view])
      switch view.outcome {
      case .accepted, .running, .done, .unknown:
        if profile == currentProfile { recordAcknowledgment(identity.requestID) }
        if let reply, !deletedIDs.contains(id), !pendingDeletionIDs.contains(id) {
          replyProjections.removeValue(forKey: id)
          replyTargets[id + ":" + identity.executionID] = reply.id
          preferences.save(replyTargets, forKey: replyKey)
        }
        await refresh(id)
        return true
      case .failed(let code):
        report?.refused = true
        fail(
          PhoneAccess.revoked(code)
            ? "This phone’s access was revoked."
            : "Your Mac didn’t take this message.", report)
        if PhoneAccess.revoked(code) {
          accessRevoked = true
          setAutomaticConnection(false)
        }
        return false
      case .draft:
        return false
      }
    } catch {
      if generation == currentGeneration { fail(error.localizedDescription, report) }
      return false
    }
  }
  public func send(
    _ text: String, attachments: [DraftAttachment] = [], reply: MessageReply? = nil,
    to id: String, identity: MessageCommandIdentity = MessageCommandIdentity(),
    report: SendFailureReport? = nil
  ) async -> Bool {
    guard canSubmit(in: id), !sending else { return false }
    let currentGeneration = generation
    let currentProfile = profile
    sending = true
    defer { if generation == currentGeneration { sending = false } }
    guard await validateNativeCommand(id, generation: currentGeneration) else { return false }
    if let phoneChat {
      return await deliverThroughOutbox(
        text, attachments: attachments, reply: reply, to: id, identity: identity,
        generation: currentGeneration, profile: currentProfile, chat: phoneChat, report: report)
    }
    do {
      let executionID = try await service.send(
        text, attachments: attachments, reply: reply, conversationID: id, identity: identity)
      if profile == currentProfile { recordAcknowledgment(identity.requestID) }
      guard generation == currentGeneration else { return true }
      if let reply, !deletedIDs.contains(id), !pendingDeletionIDs.contains(id) {
        replyProjections.removeValue(forKey: id)
        replyTargets[id + ":" + executionID] = reply.id
        preferences.save(replyTargets, forKey: replyKey)
      }
      await refresh(id)
      guard generation == currentGeneration else { return true }
      do { try await refreshList() } catch {
        if generation == currentGeneration { self.error = error.localizedDescription }
      }
      return true
    } catch {
      let known = (error as? CommandDeliveryFailure).flatMap {
        failure -> PreparedConversationCommand? in
        guard case .submit(let value) = failure.command,
          value.requestID == identity.requestID, value.executionID == identity.executionID,
          value.conversationID == id, failure.acknowledgment?.validates(failure.command) == true
        else { return nil }
        return failure.command
      }
      if let known, profile == currentProfile { recordAcknowledgment(known.requestID) }
      if let known, profile == currentProfile { rememberReply(known) }
      if known == nil, Self.refused(error) { report?.refused = true }
      if generation == currentGeneration { fail(error.localizedDescription, report) }
      if profile == currentProfile { await refreshPendingCommands() }
      return known != nil
    }
  }
  public func refreshPendingCommands() async {
    guard connected else { return }
    let expected = generation
    pendingVersion += 1
    let version = pendingVersion
    do {
      let pending = try await service.pendingCommands()
      guard generation == expected, pendingVersion == version, !Task.isCancelled else { return }
      pendingCommands = pending
      pendingLoadError = nil
    } catch {
      guard generation == expected, pendingVersion == version, !Task.isCancelled else { return }
      pendingLoadError = error.localizedDescription
    }
  }
  public func reconnectDeliveryState() async {
    guard let profile else { return }
    await connect(
      address: profile.address, credential: profile.credential, instance: profile.instance)
  }
  /// Receipt checks never dispatch. Retry is explicitly requested for the frozen intent.
  public func recoverCommand(
    _ requestID: String, retry: Bool, report: SendFailureReport? = nil
  ) async -> String? {
    guard connected, !retry || conversationAuthorityReady, pendingLoadError == nil,
      !checkingCommands.contains(requestID)
    else {
      return nil
    }
    guard let originalCommand = pendingCommands.first(where: { $0.requestID == requestID }) else {
      return nil
    }
    let expected = generation
    let originalProfile = profile
    let token = UUID()
    commandActions[requestID] = token
    checkingCommands.insert(requestID)
    defer {
      if commandActions[requestID] == token {
        commandActions.removeValue(forKey: requestID)
        checkingCommands.remove(requestID)
      }
    }
    do {
      let result: ResolvedConversationCommand?
      if retry {
        guard await validateNativeCommand(originalCommand.conversationID, generation: expected)
        else { return nil }
        result = try await service.retryCommand(requestID)
      } else {
        result = try await service.checkCommand(requestID)
      }
      guard let result else { return nil }
      guard result.command == originalCommand, result.acknowledgment.validates(result.command)
      else { throw NessaGatewayError.invalidFrame }
      if profile == originalProfile { recordAcknowledgment(requestID) }
      guard generation == expected, !Task.isCancelled else { return nil }
      if case .submit(let value) = result.command {
        rememberReply(result.command)
        await refresh(value.conversationID)
      }
      try await refreshList()
      await refreshPendingCommands()
      guard generation == expected, !Task.isCancelled else { return nil }
      if case .create(let value) = result.command { return value.conversationID }
    } catch {
      if let failure = error as? CommandDeliveryFailure, let accepted = failure.acknowledgment,
        profile == originalProfile, failure.command == originalCommand,
        accepted.validates(failure.command)
      {
        recordAcknowledgment(requestID)
        rememberReply(failure.command)
      }
      if generation == expected { fail(error.localizedDescription, report) }
      if profile == originalProfile { await refreshPendingCommands() }
    }
    return nil
  }
  private func recordAcknowledgment(_ requestID: String) {
    guard acknowledgedCommands.insert(requestID).inserted else { return }
    acknowledgmentOrder.append(requestID)
    while acknowledgmentOrder.count > 256 {
      acknowledgedCommands.remove(acknowledgmentOrder.removeFirst())
    }
  }
  private func rememberReply(_ command: PreparedConversationCommand) {
    guard case .submit(let value) = command, let parent = value.replyTo else { return }
    replyTargets[value.conversationID + ":" + value.executionID] = parent
    preferences.save(replyTargets, forKey: replyKey)
    replyProjections.removeValue(forKey: value.conversationID)
  }
  /// Sends the person's answer and says whether the gateway took it. Only the caller's screen
  /// shows a failure, since the review it belongs to is still there to answer again.
  public func answer(_ permission: NessaPermission, option: NessaPermission.Option, in id: String)
    async -> DecisionAnswer
  {
    if let ask = permission.owner { return await answer(ask, option: option, in: id) }
    return await settle(in: id, waits: { $0.reviews.contains { $0.review == permission.review } }) {
      try await $0.answer(permission, option: option, conversationID: id)
    }
  }
  /// The same for what an agent asked.
  public func answer(_ question: NessaQuestion, choices: [NessaQuestionChoice], in id: String)
    async -> DecisionAnswer
  {
    await settle(in: id, waits: { $0.questions.contains { $0.question == question.question } }) {
      try await $0.answer(question, choices: choices, conversationID: id)
    }
  }
  private func answer(_ ask: OwnerAsk, option: NessaPermission.Option, in id: String) async
    -> DecisionAnswer
  {
    if let freedom = ask.freedom(for: option) {
      guard connected else { return .failed(DecisionAnswer.notConnected) }
      let current = generation
      do {
        // Given only for an ask that still waits: another device may have said no.
        try await refreshList()
        guard asks[id]?.review == ask.askId else { return .taken }
        guard try await give(freedom, in: id) else {
          return .failed("The agent’s access didn’t change. Try again once it has stopped.")
        }
      } catch { return .failed(error.localizedDescription) }
      guard generation == current else { return .failed(DecisionAnswer.notConnected) }
    }
    let answer = await settle(
      in: id, waits: { _ in asks[id]?.review == ask.askId },
      refreshing: { try? await refreshList() }
    ) {
      try await $0.answer(ask, label: option.label, conversationID: id)
    }
    if answer == .taken, asks[id]?.review == ask.askId { asks[id] = nil }
    return answer
  }
  /// Gives the chat's agent `freedom` unless it has as much, and says whether it then has it.
  private func give(_ freedom: AgentFreedom, in id: String) async throws -> Bool {
    func has() async -> Bool {
      await refresh(id)
      return (views[id]?.run?.freedom).map { $0 >= freedom } ?? false
    }
    if await has() { return true }
    try await service.give(freedom, conversationID: id)
    // The agent starts anew with it, which takes a moment.
    for _ in 0..<20 {
      if await has() { return true }
      if conversations.first(where: { $0.id == id })?.running == true { return false }
      try await Task.sleep(for: .milliseconds(500))
    }
    return false
  }
  private func settle(
    in id: String, waits: (NessaConversationView) -> Bool,
    refreshing: () async -> Void = {},
    send: (MessagingService) async throws -> Void
  ) async -> DecisionAnswer {
    guard connected, conversationAuthorityReady, !unavailableNativeIDs.contains(id) else {
      return .failed(DecisionAnswer.notConnected)
    }
    let currentGeneration = generation
    guard await validateNativeCommand(id, generation: currentGeneration) else {
      return .failed(DecisionAnswer.notConnected)
    }
    do {
      try await send(service)
      if generation == currentGeneration {
        await refresh(id)
        await refreshing()
      }
      return .taken
    } catch {
      // The answer may have landed though its reply was lost, or another device answered
      // first. Either way the chat's own view says whether it still waits.
      if generation == currentGeneration, connected {
        await refresh(id)
        await refreshing()
        if generation == currentGeneration, connected, let view = views[id], !waits(view) {
          return .taken
        }
      }
      return .failed(error.localizedDescription)
    }
  }
  /// When something the gateway timed happened, on this phone's clock.
  func phoneTime(_ atMs: Double, in id: String) -> Date? {
    guard let view = views[id], let server = view.serverNowMs, let received = viewReceivedAt[id]
    else { return nil }
    return received.addingTimeInterval((atMs - server) / 1000)
  }
}

/// Where a send's failure goes when the message is shown in its chat: the words land here, to
/// show under that message, instead of in the connection alert.
@MainActor public final class SendFailureReport {
  public var words: String?
  /// The gateway refused it: its request id is spent, and only a new one can try again.
  public var refused = false
  public init() {}
}
