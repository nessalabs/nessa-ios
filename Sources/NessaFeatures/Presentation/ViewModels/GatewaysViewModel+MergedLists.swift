import Foundation

extension GatewaysViewModel {
  /// Stand-in `GatewayID` used to qualify routes when no registered gateway entry is active
  /// (i.e. while the fallback store owns the session). Never equal to a reported id.
  public static let fallbackGatewayID = GatewayID.standIn("fallback")

  /// Stand-in `GatewayID` for a registered slot that has not learned its server `GatewayID` yet.
  /// Never equal to a reported id.
  static func entryGatewayID(for key: GatewayEntryKey) -> GatewayID {
    GatewayID.standIn("entry:\(key.description)")
  }

  /// Everything a route to one gateway needs: its store and tasks, and the stable entry that
  /// state kept for it (such as messages still being sent) is filed under, so that state
  /// survives the gateway's id being learned mid-send. `entry` is `nil` for the fallback session.
  struct Destination {
    let gateway: GatewayID
    let entry: GatewayEntryKey?
    let store: MessagesViewModel
    let tasks: TasksViewModel
  }

  /// Where a route qualified by `gatewayID` goes, or `nil` when that gateway is gone.
  func destination(for gatewayID: GatewayID) -> Destination? {
    if gatewayID == Self.fallbackGatewayID {
      guard currentKey == nil else { return nil }
      return Destination(
        gateway: gatewayID, entry: nil, store: fallbackStore, tasks: fallbackTasks)
    }
    guard let (key, slot) = slot(for: gatewayID) else { return nil }
    return Destination(gateway: gatewayID, entry: key, store: slot.store, tasks: slot.tasks)
  }

  /// Where something started from Home goes: always the current Mac, whichever Mac's chat
  /// is newest in Recents.
  var currentDestination: Destination {
    if let currentKey, let slot = slots[currentKey] {
      return Destination(
        gateway: gatewayID(for: slot), entry: currentKey, store: slot.store, tasks: slot.tasks)
    }
    return Destination(
      gateway: Self.fallbackGatewayID, entry: nil, store: fallbackStore, tasks: fallbackTasks)
  }

  /// The one slot a `GatewayID` (reported or stand-in) resolves to. When several slots claim
  /// the same gateway, the same priority as the merged lists picks one (current, then
  /// connected), so a route, its actions, and its scope revision always agree.
  func slot(for gatewayID: GatewayID) -> (key: GatewayEntryKey, slot: Slot)? {
    preferred(
      slots.filter { key, slot in
        !slot.store.admissionRefused
          && (slot.snapshot.gatewayID == gatewayID || Self.entryGatewayID(for: key) == gatewayID)
      })
  }

  /// Whether the chat `id` can be archived now: its Mac is here and connected.
  public func canArchive(_ id: GatewayItemID) -> Bool {
    store(for: id.gateway)?.connected == true
  }

  /// Whether the chat `id` can be deleted now: its Mac is here, connected and ready.
  public func canDelete(_ id: GatewayItemID) -> Bool {
    guard let owner = store(for: id.gateway) else { return false }
    return owner.connected && owner.conversationAuthorityReady
  }

  /// One waiting decision across all live gateways.
  public struct MergedDecision: Identifiable, Equatable, Sendable {
    public let id: GatewayItemID
    public let permission: NessaPermission?
    public let source: DecisionSource
    /// Owning computer label when 2 or more computers are present; `nil` otherwise.
    public let computerLabel: String?

    public init(
      id: GatewayItemID,
      permission: NessaPermission?,
      source: DecisionSource,
      computerLabel: String?
    ) {
      self.id = id
      self.permission = permission
      self.source = source
      self.computerLabel = computerLabel
    }
  }

  struct MergedListCaches {
    struct RecentsStamp: Equatable {
      struct Entry: Equatable {
        let gatewayID: GatewayID
        let connectionRevision: Int
        let conversations: [NessaConversation]
      }
      let entries: [Entry]
    }

    struct ProjectsStamp: Equatable {
      struct Entry: Equatable {
        let gatewayID: GatewayID
        let connectionRevision: Int
        let channels: [NessaChannel]
        let pinned: [String]
      }
      let computers: [Computer]
      let filter: ComputerFilter
      let entries: [Entry]
    }

    struct AgentsGlanceStamp: Equatable {
      struct Entry: Equatable {
        let gatewayID: GatewayID
        let connectionRevision: Int
        let glance: AgentsGlance
        let updatedAtByID: [String: Double]
      }
      let entries: [Entry]
    }

    struct DecisionsStamp: Equatable {
      struct Entry: Equatable {
        let id: GatewayItemID
        let permission: NessaPermission?
        let source: DecisionSource
        let computerLabel: String?
      }
      let entries: [Entry]
    }

    struct TasksStamp: Equatable {
      struct Entry: Equatable {
        let gatewayID: GatewayID
        let connectionRevision: Int
        let board: NessaTaskBoard
      }
      let entries: [Entry]
    }

    var recents: (stamp: RecentsStamp, value: [GatewayItem<NessaConversation>])?
    var projects: (stamp: ProjectsStamp, value: [ProjectGroup<GatewayItem<NessaChannel>>])?
    var agentsGlance: (stamp: AgentsGlanceStamp, value: GatewayAgentsGlance)?
    var decisions: (stamp: DecisionsStamp, value: [MergedDecision])?
    var tasks: (stamp: TasksStamp, value: GatewayTaskBoards)?
  }

  /// The `GatewayID` used to qualify items owned by `current`.
  public var currentGatewayID: GatewayID {
    if let currentKey, let slot = slots[currentKey] {
      return gatewayID(for: slot)
    }
    return Self.fallbackGatewayID
  }

  /// Known computers in canonical `Computers` order (sorted by label, then byte-wise `GatewayID`).
  public var computers: [Computer] {
    Computers.computers(of: effectiveComputerSnapshots)
  }

  /// Effective computer filter for the UI: falls back to `.all` when fewer than 2 computers
  /// are present or the persisted target is no longer present.
  public var shownFilter: ComputerFilter {
    filter.shown(for: computers)
  }

  /// Whether multi-computer switcher/chooser controls should be shown (only with 2+ computers).
  public var showsComputerSwitcher: Bool {
    computers.count >= 2
  }

  /// Whether merged lists should show per-Mac labels (only with 2+ computers and filter `.all`).
  public var showsComputerLabels: Bool {
    computers.count >= 2 && shownFilter == .all
  }

  /// Default gateway for a new chat started from Home, chosen via `NewChatTarget.choose`.
  /// Returns `nil` when multiple computers exist and none is unambiguously preferred (meaning ask).
  public var defaultNewChatGatewayID: GatewayID? {
    NewChatTarget.choose(
      filter: shownFilter,
      lastUsed: lastUsedComputer,
      computers: computers
    )
  }

  /// Where a new chat goes, or why it can't go anywhere yet.
  enum NewChatResolution {
    /// A computer is clear and live: the chat goes here.
    case ready(Destination)
    /// Several computers and none clear: the person picks one.
    case ask
    /// The chosen computer has no live connection here; nothing else stands in for it.
    case unavailable(GatewayID)
  }

  /// Where a new chat goes. With fewer than two computers it is the current Mac. Otherwise it
  /// is `target` when one was picked, else the `NewChatTarget.choose` default; a chosen
  /// computer that doesn't resolve is `.unavailable`, never another Mac.
  func resolveNewChat(on target: GatewayID? = nil) -> NewChatResolution {
    guard showsComputerSwitcher else { return .ready(currentDestination) }
    guard let chosen = target ?? defaultNewChatGatewayID else { return .ask }
    guard let destination = destination(for: chosen) else { return .unavailable(chosen) }
    return .ready(destination)
  }

  /// Whether a new chat can be started from `resolution`: the chosen computer can make one,
  /// or, while asking, at least one computer can.
  func canStartNewChat(_ resolution: NewChatResolution) -> Bool {
    switch resolution {
    case .ready(let destination):
      return destination.store.canCreateChat
    case .ask:
      return computers.contains { store(for: $0.gatewayID)?.canCreateChat == true }
    case .unavailable:
      return false
    }
  }

  /// Remembers `destination` as the last computer used, once a chat has been made there.
  func noteNewChatMade(on destination: Destination) {
    guard !destination.gateway.isStandIn else { return }
    setLastUsedComputer(destination.gateway)
  }

  /// The computer an entry's live slot reports, when it is one of `computers`.
  func computerID(forEntry key: GatewayEntryKey) -> GatewayID? {
    guard let gatewayID = slots[key]?.snapshot.gatewayID,
      computers.contains(where: { $0.gatewayID == gatewayID })
    else { return nil }
    return gatewayID
  }

  /// Human-readable label for a gateway, resolved via `Computers` first, then slots.
  public func label(for gatewayID: GatewayID) -> String? {
    if let computer = computers.first(where: { $0.gatewayID == gatewayID }) {
      return computer.label
    }
    return slot(for: gatewayID)?.slot.snapshot.label
  }

  /// Active destinations participating in merged lists and cross-gateway tasks.
  var activeDestinations: [Destination] {
    if let currentKey, let currentSlot = slots[currentKey] {
      switch currentSlot.source {
      case .organization, .address:
        return [
          Destination(
            gateway: gatewayID(for: currentSlot), entry: currentKey,
            store: currentSlot.store, tasks: currentSlot.tasks)
        ]
      case .accountMac:
        break
      }
    }

    let macSlots = slots.filter { _, slot in
      guard case .accountMac = slot.source else { return false }
      return !slot.store.admissionRefused && slot.snapshot.status != .refused
    }

    if macSlots.isEmpty {
      if let currentKey, let currentSlot = slots[currentKey] {
        return [
          Destination(
            gateway: gatewayID(for: currentSlot), entry: currentKey,
            store: currentSlot.store, tasks: currentSlot.tasks)
        ]
      }
      return [
        Destination(
          gateway: Self.fallbackGatewayID, entry: nil,
          store: fallbackStore, tasks: fallbackTasks)
      ]
    }

    // Deduplicate by GatewayID, preferring the current slot, then connected slots.
    let byGateway = Dictionary(grouping: macSlots, by: { gatewayID(for: $0.value) })
      .compactMapValues { preferred($0) }

    return byGateway
      .sorted { $0.key.rawValue.utf8.lexicographicallyPrecedes($1.key.rawValue.utf8) }
      .map {
        Destination(
          gateway: $0.key, entry: $0.value.key,
          store: $0.value.slot.store, tasks: $0.value.slot.tasks)
      }
  }

  /// Active destinations filtered by `shownFilter`.
  var filteredActiveDestinations: [Destination] {
    let activeFilter = shownFilter
    return activeDestinations.filter { activeFilter.shows($0.gateway) }
  }

  /// Active `(gatewayID, store)` pairs participating in merged lists.
  var activeEntries: [(gatewayID: GatewayID, store: MessagesViewModel)] {
    activeDestinations.map { ($0.gateway, $0.store) }
  }

  /// Active `(gatewayID, store)` pairs filtered by `shownFilter`.
  var filteredActiveEntries: [(gatewayID: GatewayID, store: MessagesViewModel)] {
    filteredActiveDestinations.map { ($0.gateway, $0.store) }
  }

  /// Merged recent conversations across filtered live Macs, newest first (`updatedAtMs`),
  /// memoized per entry `connectionRevision` and visible conversation snapshot.
  public var recents: [GatewayItem<NessaConversation>] {
    let entries = filteredActiveEntries
    let stamp = MergedListCaches.RecentsStamp(
      entries: entries.map { entry in
        MergedListCaches.RecentsStamp.Entry(
          gatewayID: entry.gatewayID,
          connectionRevision: entry.store.connectionRevision,
          conversations: entry.store.visibleConversations
        )
      }
    )
    if let cached = mergedCaches.recents, cached.stamp == stamp {
      return cached.value
    }

    var merged: [GatewayItem<NessaConversation>] = []
    for entry in stamp.entries {
      for conversation in entry.conversations {
        merged.append(GatewayItem(gateway: entry.gatewayID, value: conversation))
      }
    }
    merged.sort { lhs, rhs in
      if lhs.value.updatedAtMs != rhs.value.updatedAtMs {
        return lhs.value.updatedAtMs > rhs.value.updatedAtMs
      }
      return lhs.id.token < rhs.id.token
    }
    mergedCaches.recents = (stamp, merged)
    return merged
  }

  /// The computers shown by `shownFilter` that have chats in no project, in `computers` order.
  var gatewaysWithLooseChats: [GatewayID] {
    let found = filteredActiveEntries.filter { !$0.store.looseConversations.isEmpty }
      .map(\.gatewayID)
    let known = computers.map(\.gatewayID).filter { found.contains($0) }
    return known + found.filter { !known.contains($0) }
  }

  /// Merged projects grouped by computer when 2+ computers are present and filter is `.all`,
  /// memoized per entry `connectionRevision`, channel list, and `shownFilter`.
  public var projects: [ProjectGroup<GatewayItem<NessaChannel>>] {
    let entries = filteredActiveEntries
    let currentComputers = computers
    let activeFilter = shownFilter
    let stamp = MergedListCaches.ProjectsStamp(
      computers: currentComputers,
      filter: activeFilter,
      entries: entries.map { entry in
        MergedListCaches.ProjectsStamp.Entry(
          gatewayID: entry.gatewayID,
          connectionRevision: entry.store.connectionRevision,
          channels: entry.store.channels,
          pinned: entry.store.pinnedProjects
        )
      }
    )
    if let cached = mergedCaches.projects, cached.stamp == stamp {
      return cached.value
    }

    var allChannels: [GatewayItem<NessaChannel>] = []
    for entry in stamp.entries {
      let pinned = Set(entry.pinned)
      let channels =
        entry.channels.filter { pinned.contains($0.channelId) }
        + entry.channels.filter { !pinned.contains($0.channelId) }
      allChannels += channels.map { GatewayItem(gateway: entry.gatewayID, value: $0) }
    }
    let grouped = Computers.projectGroups(
      allChannels,
      computers: currentComputers,
      filter: activeFilter
    )
    mergedCaches.projects = (stamp, grouped)
    return grouped
  }

  /// Merged `AgentsGlance` summed across filtered live Macs, newest first within each group,
  /// memoized per entry `connectionRevision` and glance state.
  public var agentsGlance: GatewayAgentsGlance {
    let entries = filteredActiveEntries
    let stamp = MergedListCaches.AgentsGlanceStamp(
      entries: entries.map { entry in
        let visible = entry.store.visibleConversations
        var updatedAtByID: [String: Double] = [:]
        updatedAtByID.reserveCapacity(visible.count)
        for conversation in visible {
          updatedAtByID[conversation.id] = conversation.updatedAtMs
        }
        return MergedListCaches.AgentsGlanceStamp.Entry(
          gatewayID: entry.gatewayID,
          connectionRevision: entry.store.connectionRevision,
          glance: entry.store.agentsGlance,
          updatedAtByID: updatedAtByID
        )
      }
    )
    if let cached = mergedCaches.agentsGlance, cached.stamp == stamp {
      return cached.value
    }

    var groups: [AgentsGroup: [GatewayItemID]] = [:]
    for group in AgentsGroup.allCases {
      var bucket: [(id: GatewayItemID, updatedAtMs: Double)] = []
      for entry in stamp.entries {
        for rawID in entry.glance.ids(group) {
          let itemID = GatewayItemID(gateway: entry.gatewayID, raw: rawID)
          bucket.append((itemID, entry.updatedAtByID[rawID] ?? 0))
        }
      }
      bucket.sort { lhs, rhs in
        if lhs.updatedAtMs != rhs.updatedAtMs {
          return lhs.updatedAtMs > rhs.updatedAtMs
        }
        return lhs.id.token < rhs.id.token
      }
      if !bucket.isEmpty {
        groups[group] = bucket.map(\.id)
      }
    }

    let result = GatewayAgentsGlance(groups: groups)
    mergedCaches.agentsGlance = (stamp, result)
    return result
  }

  /// Whether every computer shown has had its waiting decisions read, one without any too.
  var waitsAreRead: Bool { filteredActiveEntries.allSatisfy { $0.store.waitsAreRead } }

  /// Merged waiting decisions across all live Macs, newest first.
  public var decisions: [MergedDecision] {
    let ids = agentsGlance.ids(.needsYou)
    let showLabels = showsComputerLabels
    var stampEntries: [MergedListCaches.DecisionsStamp.Entry] = []
    stampEntries.reserveCapacity(ids.count)
    for itemID in ids {
      guard let store = store(for: itemID.gateway) else { continue }
      stampEntries.append(
        MergedListCaches.DecisionsStamp.Entry(
          id: itemID,
          permission: store.waitingPermission(in: itemID.raw),
          source: store.decisionSource(for: itemID.raw),
          computerLabel: showLabels ? label(for: itemID.gateway) : nil
        )
      )
    }
    let stamp = MergedListCaches.DecisionsStamp(entries: stampEntries)
    if let cached = mergedCaches.decisions, cached.stamp == stamp {
      return cached.value
    }

    let result = stampEntries.map {
      MergedDecision(
        id: $0.id,
        permission: $0.permission,
        source: $0.source,
        computerLabel: $0.computerLabel
      )
    }
    mergedCaches.decisions = (stamp, result)
    return result
  }

  /// Merged task boards across all active gateways, memoized per entry `connectionRevision`
  /// and board snapshot. Pass `shownFilter` to `groups`/`counts`/`sections`.
  public var tasks: GatewayTaskBoards {
    let entries = activeDestinations
    let stamp = MergedListCaches.TasksStamp(
      entries: entries.map { destination in
        MergedListCaches.TasksStamp.Entry(
          gatewayID: destination.gateway,
          connectionRevision: destination.store.connectionRevision,
          board: destination.tasks.board
        )
      }
    )
    if let cached = mergedCaches.tasks, cached.stamp == stamp {
      return cached.value
    }

    var boards: [GatewayID: NessaTaskBoard] = [:]
    boards.reserveCapacity(stamp.entries.count)
    for entry in stamp.entries {
      boards[entry.gatewayID] = entry.board
    }
    let result = GatewayTaskBoards(boards)
    mergedCaches.tasks = (stamp, result)
    return result
  }

  /// Whether at least one active gateway advertises task support.
  public var tasksAvailable: Bool {
    activeDestinations.contains { $0.tasks.available }
  }

  /// Returns the first pending task error for `gatewayID` (when scoped to one gateway) or
  /// across active gateways matching `filter`, so task errors surface on the screen that owns
  /// them rather than leaking onto the current Mac.
  public func taskError(
    for gatewayID: GatewayID? = nil,
    filter: ComputerFilter = .all
  ) -> (gatewayID: GatewayID, message: String)? {
    if let gatewayID {
      guard let message = tasks(for: gatewayID)?.error else { return nil }
      return (gatewayID, message)
    }
    for destination in activeDestinations where filter.shows(destination.gateway) {
      if let message = destination.tasks.error {
        return (destination.gateway, message)
      }
    }
    return nil
  }

  /// Clears a displayed task error on `gatewayID`'s `TasksViewModel`.
  public func clearTaskError(for gatewayID: GatewayID) {
    tasks(for: gatewayID)?.error = nil
  }

  /// Per-gateway delivery scope revisions for path pruning.
  /// When a gateway disappears or its revision changes, only that gateway's routes are pruned.
  public var gatewayScopeRevisions: [GatewayID: Int] {
    if slots.isEmpty {
      return [Self.fallbackGatewayID: fallbackStore.deliveryScopeRevision]
    }
    var revisions: [GatewayID: Int] = [:]
    for (key, slot) in slots where !slot.store.admissionRefused {
      revisions[Self.entryGatewayID(for: key)] = slot.store.deliveryScopeRevision
      // A reported id several slots claim takes the revision of the slot it resolves to.
      if let gwID = slot.snapshot.gatewayID, revisions[gwID] == nil,
        let owner = self.slot(for: gwID)
      {
        revisions[gwID] = owner.slot.store.deliveryScopeRevision
      }
    }
    if currentKey == nil {
      revisions[Self.fallbackGatewayID] = fallbackStore.deliveryScopeRevision
    }
    return revisions
  }

  /// Returns the gateways whose routes should be pruned when moving from `previous` to `current`
  /// scope revisions: gateways that disappeared or whose `deliveryScopeRevision` changed.
  public static func affectedGateways(
    from previous: [GatewayID: Int],
    to current: [GatewayID: Int]
  ) -> Set<GatewayID> {
    var affected: Set<GatewayID> = []
    for (gatewayID, previousRevision) in previous {
      if current[gatewayID] != previousRevision {
        affected.insert(gatewayID)
      }
    }
    return affected
  }

  /// The activity of every project listed in `groups`, each computer's chats read once.
  func projectActivity(on groups: [ProjectGroup<GatewayItem<NessaChannel>>])
    -> [GatewayItemID: ProjectActivity]
  {
    var byComputer: [GatewayID: [String: ProjectActivity]] = [:]
    var result: [GatewayItemID: ProjectActivity] = [:]
    for item in groups.flatMap(\.channels) {
      if byComputer[item.gateway] == nil {
        byComputer[item.gateway] = store(for: item.gateway)?.projectActivity() ?? [:]
      }
      result[item.id] = byComputer[item.gateway]?[item.value.id]
    }
    return result
  }

  // MARK: - Per-item actions routed to the owning store

  public func togglePin(_ id: GatewayItemID) {
    store(for: id.gateway)?.togglePin(id.raw)
  }

  public func toggleAlerts(_ id: GatewayItemID) {
    store(for: id.gateway)?.toggleAlerts(id.raw)
  }

  public func markUnread(_ id: GatewayItemID) {
    store(for: id.gateway)?.markUnread(id.raw)
  }

  public func setArchived(_ archived: Bool, conversationID id: GatewayItemID) async {
    await store(for: id.gateway)?.setArchived(archived, conversationID: id.raw)
  }

  public func deleteConversation(_ id: GatewayItemID) async {
    await store(for: id.gateway)?.deleteConversations([id.raw])
  }

  public func answer(
    _ permission: NessaPermission,
    option: NessaPermission.Option,
    in id: GatewayItemID
  ) async -> DecisionAnswer {
    guard let store = store(for: id.gateway) else { return .failed(DecisionAnswer.notConnected) }
    return await store.answer(permission, option: option, in: id.raw)
  }

  /// Pull-to-refresh across all live stores; reconnects the current Mac when none are connected.
  public func refreshAll() async {
    let connected = activeEntries.filter { $0.store.connected }
    if connected.isEmpty {
      await reconnectCurrent()
      return
    }
    for entry in connected { await readList(of: entry.store) }
  }

  /// Pull-to-refresh on a page of one computer: reads its chats again, or reconnects it,
  /// whatever the other computers do.
  func refresh(_ gateway: GatewayID) async {
    guard let owner = destination(for: gateway) else { return }
    if owner.store.connected {
      await readList(of: owner.store)
    } else if let key = owner.entry {
      await reconnect(key)
    } else {
      await reconnectCurrent()
    }
  }

  private func readList(of store: MessagesViewModel) async {
    do {
      try await store.refreshList()
    } catch {
      store.error = error.localizedDescription
    }
  }

  // MARK: - Private helpers

  func gatewayID(for slot: Slot) -> GatewayID {
    slot.snapshot.gatewayID ?? Self.entryGatewayID(for: slot.snapshot.key)
  }

  private var effectiveComputerSnapshots: [GatewaySnapshot] {
    if let currentKey, let currentSlot = slots[currentKey] {
      switch currentSlot.source {
      case .organization, .address:
        return [snapshot(for: currentKey) ?? currentSlot.snapshot]
      case .accountMac:
        break
      }
    }

    var byGateway: [GatewayID: GatewaySnapshot] = [:]
    for snapshot in snapshots {
      guard let gwID = snapshot.gatewayID else { continue }
      if let slot = slots[snapshot.key], slot.store.admissionRefused { continue }
      if let existing = byGateway[gwID] {
        if snapshotPriority(snapshot) > snapshotPriority(existing) {
          byGateway[gwID] = snapshot
        }
      } else {
        byGateway[gwID] = snapshot
      }
    }
    return Array(byGateway.values)
  }

  private func slotPriority(_ slot: Slot) -> Int {
    var score = 0
    if slot.snapshot.key == currentKey { score += 4 }
    if slot.store.connected { score += 2 }
    if slot.snapshot.status == .connected { score += 1 }
    return score
  }

  /// The highest-priority slot of `candidates`, ties broken by entry key so the choice never
  /// depends on dictionary order.
  private func preferred<Candidates: Collection>(_ candidates: Candidates)
    -> (key: GatewayEntryKey, slot: Slot)?
  where Candidates.Element == (key: GatewayEntryKey, value: Slot) {
    candidates.max { lhs, rhs in
      let left = slotPriority(lhs.value)
      let right = slotPriority(rhs.value)
      if left != right { return left < right }
      // Larger is preferred by `max`, so the smaller key wins a tie.
      return lhs.key.description > rhs.key.description
    }.map { (key: $0.key, slot: $0.value) }
  }

  private func snapshotPriority(_ snapshot: GatewaySnapshot) -> Int {
    var score = 0
    if snapshot.key == currentKey { score += 4 }
    if snapshot.status == .connected { score += 2 }
    if snapshot.status.isActiveSession { score += 1 }
    return score
  }
}

extension GatewaysViewModel {
  /// Every computer's archived chats, for telling one of many apart at once.
  var archivedChats: Set<GatewayItemID> { chats { $0.archivedChats } }
  /// Every computer's chats with a reply that wasn't looked at.
  var unreadChats: Set<GatewayItemID> { chats { $0.unreadChats } }

  private func chats(_ ids: (MessagesViewModel) -> [String]) -> Set<GatewayItemID> {
    Set(
      activeDestinations.flatMap { owner in
        ids(owner.store).map { GatewayItemID(gateway: owner.gateway, raw: $0) }
      })
  }
}
