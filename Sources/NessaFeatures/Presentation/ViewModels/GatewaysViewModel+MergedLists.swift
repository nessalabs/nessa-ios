import Foundation

extension GatewaysViewModel {
  /// Synthetic `GatewayID` used to qualify routes when no registered gateway entry is active
  /// (i.e. while the fallback store owns the session).
  public static let fallbackGatewayID = GatewayID(rawValue: "fallback")!

  /// Synthetic `GatewayID` for a registered slot that has not learned its server `GatewayID` yet.
  static func entryGatewayID(for key: GatewayEntryKey) -> GatewayID {
    GatewayID(rawValue: "entry:\(key.description)")!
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
      }
      let computers: [Computer]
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

    var recents: (stamp: RecentsStamp, value: [GatewayItem<NessaConversation>])?
    var projects: (stamp: ProjectsStamp, value: [ProjectGroup<GatewayItem<NessaChannel>>])?
    var agentsGlance: (stamp: AgentsGlanceStamp, value: GatewayAgentsGlance)?
    var decisions: (stamp: DecisionsStamp, value: [MergedDecision])?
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

  /// Whether merged lists should show per-Mac labels and project group headers (only with 2+ computers).
  public var showsComputerLabels: Bool {
    computers.count >= 2
  }

  /// Human-readable label for a gateway, resolved via `Computers` first, then slots.
  public func label(for gatewayID: GatewayID) -> String? {
    if let computer = computers.first(where: { $0.gatewayID == gatewayID }) {
      return computer.label
    }
    if let slot = slots.values.first(where: {
      $0.snapshot.gatewayID == gatewayID || Self.entryGatewayID(for: $0.snapshot.key) == gatewayID
    }) {
      return slot.snapshot.label
    }
    return nil
  }

  /// Active `(gatewayID, store)` pairs participating in merged lists.
  var activeEntries: [(gatewayID: GatewayID, store: MessagesViewModel)] {
    if let currentKey, let currentSlot = slots[currentKey] {
      switch currentSlot.source {
      case .organization, .address:
        return [(gatewayID(for: currentSlot), currentSlot.store)]
      case .accountMac:
        break
      }
    }

    let macSlots = slots.values.filter { slot in
      guard case .accountMac = slot.source else { return false }
      return !slot.store.admissionRefused && slot.snapshot.status != .refused
    }

    if macSlots.isEmpty {
      if let currentKey, let currentSlot = slots[currentKey] {
        return [(gatewayID(for: currentSlot), currentSlot.store)]
      }
      return [(Self.fallbackGatewayID, fallbackStore)]
    }

    // Deduplicate by GatewayID, preferring the current slot, then connected slots.
    var byGateway: [GatewayID: Slot] = [:]
    for slot in macSlots {
      let gwID = gatewayID(for: slot)
      if let existing = byGateway[gwID] {
        if slotPriority(slot) > slotPriority(existing) {
          byGateway[gwID] = slot
        }
      } else {
        byGateway[gwID] = slot
      }
    }

    return byGateway
      .sorted { $0.key.rawValue.utf8.lexicographicallyPrecedes($1.key.rawValue.utf8) }
      .map { ($0.key, $0.value.store) }
  }

  /// Merged recent conversations across all live Macs, newest first (`updatedAtMs`),
  /// memoized per entry `connectionRevision` and visible conversation snapshot.
  public var recents: [GatewayItem<NessaConversation>] {
    let entries = activeEntries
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

  /// Merged projects grouped by computer when 2+ computers are present,
  /// memoized per entry `connectionRevision` and channel list.
  public var projects: [ProjectGroup<GatewayItem<NessaChannel>>] {
    let entries = activeEntries
    let currentComputers = computers
    let stamp = MergedListCaches.ProjectsStamp(
      computers: currentComputers,
      entries: entries.map { entry in
        MergedListCaches.ProjectsStamp.Entry(
          gatewayID: entry.gatewayID,
          connectionRevision: entry.store.connectionRevision,
          channels: entry.store.channels
        )
      }
    )
    if let cached = mergedCaches.projects, cached.stamp == stamp {
      return cached.value
    }

    var allChannels: [GatewayItem<NessaChannel>] = []
    for entry in stamp.entries {
      for channel in entry.channels {
        allChannels.append(GatewayItem(gateway: entry.gatewayID, value: channel))
      }
    }
    let grouped = Computers.projectGroups(
      allChannels,
      computers: currentComputers,
      filter: .all
    )
    mergedCaches.projects = (stamp, grouped)
    return grouped
  }

  /// Merged `AgentsGlance` summed across all live Macs, newest first within each group,
  /// memoized per entry `connectionRevision` and glance state.
  public var agentsGlance: GatewayAgentsGlance {
    let entries = activeEntries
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

  /// Per-gateway delivery scope revisions for path pruning.
  /// When a gateway disappears or its revision changes, only that gateway's routes are pruned.
  public var gatewayScopeRevisions: [GatewayID: Int] {
    if slots.isEmpty {
      return [Self.fallbackGatewayID: fallbackStore.deliveryScopeRevision]
    }
    var revisions: [GatewayID: Int] = [:]
    for (key, slot) in slots where !slot.store.admissionRefused {
      let revision = slot.store.deliveryScopeRevision
      revisions[Self.entryGatewayID(for: key)] = revision
      if let gwID = slot.snapshot.gatewayID {
        revisions[gwID] = revision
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
  ) async {
    await store(for: id.gateway)?.answer(permission, option: option, in: id.raw)
  }

  /// Pull-to-refresh across all live stores; reconnects the current Mac when none are connected.
  public func refreshAll() async {
    let connected = activeEntries.filter { $0.store.connected }
    if connected.isEmpty {
      await reconnectCurrent()
      return
    }
    for entry in connected {
      do {
        try await entry.store.refreshList()
      } catch {
        entry.store.error = error.localizedDescription
      }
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

  private func snapshotPriority(_ snapshot: GatewaySnapshot) -> Int {
    var score = 0
    if snapshot.key == currentKey { score += 4 }
    if snapshot.status == .connected { score += 2 }
    if snapshot.status.isActiveSession { score += 1 }
    return score
  }
}
