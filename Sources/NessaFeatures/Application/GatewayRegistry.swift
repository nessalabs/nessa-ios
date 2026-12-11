import Foundation

/// Refusal thrown during handshake when a gateway's reported `GatewayID` is
/// already owned by another live session in `GatewayRegistry`.
public enum GatewayAdmissionRefusal: LocalizedError, Equatable, Sendable {
  case duplicate

  public var errorDescription: String? {
    switch self {
    case .duplicate:
      return "Already connected to this computer."
    }
  }
}

/// Port through which `GatewayRegistry` mounts and closes non-current
/// per-gateway stores under multi-live policy.
public protocol GatewayMounting: Sendable {
  func mount(key: GatewayEntryKey, version: Int) async
  func close(key: GatewayEntryKey) async
}

/// Owns the registered gateway records, active-session admission state,
/// selection precedence, and per-entry connection machines for non-current Macs.
///
/// The current entry keeps its slice-4 store lifecycle (recovery, resume/suspend,
/// Disconnect/Connect, `reconnectLinked`). Non-current approved Macs are driven
/// in the foreground by `GatewayConnectionPolicy` + `GatewayEntryMachine`
/// (2-dial cap, probe backoff, stale-mount fence, and directory sightings) while
/// an approved Mac is active (organization concurrency is slice 9).
public actor GatewayRegistry {
  private var state = GatewayRegistryState()
  private var machines: [GatewayEntryKey: GatewayEntryState] = [:]
  private var directoryUpdatedAtMs: [GatewayEntryKey: UInt64] = [:]
  private var lastConnectedAtMs: [GatewayEntryKey: UInt64] = [:]
  private var probeTasks: [GatewayEntryKey: (token: Int, task: Task<Void, Never>)] = [:]
  private var currentDetail: String?
  private var currentDesktopID: UUID?
  private var explicitSelectedKey: GatewayEntryKey?
  private var organizationKey: GatewayEntryKey?
  private var fixedAddressKey: GatewayEntryKey?
  private var foreground = true
  private var automaticConnectionEnabled = true
  private var mounting: (any GatewayMounting)?
  private let probeSleep: @Sendable (Duration) async throws -> Void
  private let nowMs: @Sendable () -> UInt64
  private var snapshotContinuations: [UUID: AsyncStream<[GatewaySnapshot]>.Continuation] = [:]

  public init(
    probeSleep: @escaping @Sendable (Duration) async throws -> Void = {
      try await Task.sleep(for: $0)
    },
    nowMs: @escaping @Sendable () -> UInt64 = {
      UInt64(Date().timeIntervalSince1970 * 1000)
    }
  ) {
    self.probeSleep = probeSleep
    self.nowMs = nowMs
  }

  /// Installs the mounting port used to start and close non-current entries.
  public func setMounting(_ mounting: (any GatewayMounting)?) {
    self.mounting = mounting
  }

  /// Stream of gateway snapshots, yielding the current list immediately and
  /// again whenever entries or statuses change.
  public func snapshots() -> AsyncStream<[GatewaySnapshot]> {
    let token = UUID()
    let (stream, continuation) = AsyncStream<[GatewaySnapshot]>.makeStream(
      bufferingPolicy: .bufferingNewest(1))
    continuation.onTermination = { [weak self] _ in
      Task { await self?.removeSnapshotContinuation(token) }
    }
    snapshotContinuations[token] = continuation
    continuation.yield(buildSnapshots())
    return stream
  }

  public func currentSnapshots() -> [GatewaySnapshot] {
    buildSnapshots()
  }

  public func entry(for key: GatewayEntryKey) -> GatewayRegistryEntry? {
    state.entries[key]
  }

  public func machineState(for key: GatewayEntryKey) -> GatewayEntryState? {
    machines[key]
  }

  /// The entry selected to be current (fixed `.address` > explicit selection >
  /// organization > current Mac).
  public func activeKey() -> GatewayEntryKey? {
    selectedLiveKey()
  }

  /// Synchronizes the registry's records with the approved Macs, optional
  /// organization, and optional fixed `.address` connection.
  ///
  /// Returns any entry keys that were removed so the presentation layer can
  /// suspend their stores before dropping their slots.
  @discardableResult
  public func sync(
    desktops: [LinkedDesktop],
    currentDesktopID: UUID?,
    organization: HostedOrganization?,
    fixedAddress: String? = nil
  ) -> [GatewayEntryKey] {
    let desktopSelectionChanged = self.currentDesktopID != currentDesktopID
    self.currentDesktopID = currentDesktopID
    if desktopSelectionChanged {
      explicitSelectedKey = nil
    }

    var desiredKeys: Set<GatewayEntryKey> = []
    var removedKeys: [GatewayEntryKey] = []

    if let fixedAddress, !fixedAddress.isEmpty {
      let existing = fixedAddressKey.flatMap { state.entries[$0] }
      let key = state.upsert(
        GatewayRegistryEntry(
          key: fixedAddressKey ?? GatewayEntryKey(),
          source: .address(fixedAddress),
          gatewayID: existing?.gatewayID,
          status: existing?.status ?? .idle
        ))
      fixedAddressKey = key
      ensureMachine(for: key, gatewayID: existing?.gatewayID)
      desiredKeys.insert(key)
    } else if let existingFixed = fixedAddressKey {
      fixedAddressKey = nil
      removeEntry(existingFixed)
      removedKeys.append(existingFixed)
    }

    if let organization {
      let key: GatewayEntryKey
      if let existingOrg = organizationKey,
        case .organization(let currentOrg) = state.entries[existingOrg]?.source,
        currentOrg.origin == organization.origin
      {
        key = existingOrg
      } else {
        if let existingOrg = organizationKey {
          removeEntry(existingOrg)
          removedKeys.append(existingOrg)
        }
        key = GatewayEntryKey()
        organizationKey = key
      }
      let existing = state.entries[key]
      state.upsert(
        GatewayRegistryEntry(
          key: key,
          source: .organization(organization),
          gatewayID: existing?.gatewayID,
          status: existing?.status ?? .idle
        ))
      ensureMachine(for: key, gatewayID: existing?.gatewayID)
      desiredKeys.insert(key)
    } else if let existingOrg = organizationKey {
      organizationKey = nil
      removeEntry(existingOrg)
      removedKeys.append(existingOrg)
    }

    for desktop in desktops {
      let key = GatewayEntryKey(desktop.id)
      desiredKeys.insert(key)
      let existing = state.entries[key]
      let knownGatewayID =
        existing?.gatewayID ?? desktop.gatewayID.flatMap(GatewayID.init(rawValue:))
      state.upsert(
        GatewayRegistryEntry(
          key: key,
          source: .accountMac(desktop),
          gatewayID: knownGatewayID,
          status: existing?.status ?? .idle,
          linkedAtMs: desktop.linkedAtMs
        ))
      ensureMachine(for: key, gatewayID: knownGatewayID)
    }

    let staleKeys = state.entries.keys
      .filter { !desiredKeys.contains($0) }
      .sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
    for key in staleKeys {
      removeEntry(key)
      removedKeys.append(key)
    }

    if let explicitSelectedKey, state.entries[explicitSelectedKey] == nil {
      self.explicitSelectedKey = nil
    }

    publishSnapshots()
    return removedKeys
  }

  /// Registers or updates a single entry directly without reconciling other entries.
  public func register(
    key: GatewayEntryKey,
    source: GatewaySource,
    gatewayID: GatewayID? = nil
  ) {
    let existing = state.entries[key]
    let resolvedID = gatewayID ?? existing?.gatewayID
    state.upsert(
      GatewayRegistryEntry(
        key: key,
        source: source,
        gatewayID: resolvedID,
        status: existing?.status ?? .idle,
        linkedAtMs: source.linkedAtMs
      ))
    ensureMachine(for: key, gatewayID: resolvedID)
    if case .organization = source {
      organizationKey = key
    } else if case .address = source {
      fixedAddressKey = key
    }
    publishSnapshots()
  }

  /// Explicitly selects a registered entry to be the current entry.
  public func select(_ key: GatewayEntryKey?) {
    explicitSelectedKey = key
    if let key, case .accountMac(let desktop) = state.entries[key]?.source {
      currentDesktopID = desktop.id
    }
    publishSnapshots()
  }

  /// Updates whether automatic connection is enabled (false after Disconnect).
  /// When turned off, all non-current entries close and no Mac auto-connects.
  public func setAutomaticConnectionEnabled(_ enabled: Bool, reconcile: Bool = true) async {
    guard automaticConnectionEnabled != enabled else { return }
    automaticConnectionEnabled = enabled
    if reconcile {
      await reconcilePolicy()
    }
  }

  /// Records the app's foreground state. Backgrounding cancels all probe timers
  /// and transitions non-current entries to idle; foregrounding resets probe
  /// backoff and reconciles policy.
  public func setForeground(_ active: Bool) async {
    guard foreground != active else { return }
    foreground = active
    cancelAllProbes()
    let current = selectedLiveKey()
    if active {
      for key in state.entries.keys where key != current {
        guard let machine = machines[key] else { continue }
        let step = GatewayEntryMachine.step(machine, .foreground)
        machines[key] = step.state
        state.updateStatus(step.state.connectionState, for: key)
      }
      await reconcilePolicy()
    } else {
      for key in state.entries.keys {
        if key != current, let machine = machines[key] {
          let step = GatewayEntryMachine.step(machine, .demand(.idle))
          machines[key] = step.state
          state.updateStatus(step.state.connectionState, for: key)
        } else {
          state.updateStatus(.idle, for: key)
        }
      }
      currentDetail = nil
      publishSnapshots()
    }
  }

  /// Records the current entry's observed status from its slice-4 store lifecycle.
  public func syncCurrentStatus(
    _ status: GatewayConnectionState,
    gatewayID: GatewayID? = nil,
    detail: String? = nil,
    for key: GatewayEntryKey
  ) {
    guard var entry = state.entries[key] else { return }
    entry.status = status
    if let gatewayID {
      entry.gatewayID = gatewayID
    }
    state.upsert(entry)
    if key == selectedLiveKey() {
      currentDetail = detail
    }
    if status == .connected {
      lastConnectedAtMs[key] = nowMs()
    }
    var machine = machines[key] ?? GatewayEntryState(gatewayID: entry.gatewayID)
    if let gatewayID = entry.gatewayID {
      machine.gatewayID = gatewayID
    }
    switch status {
    case .connected:
      machine.phase = .connected
      machine.again = true
      machine.mount = max(1, machine.mount)
      machine.detail = nil
      machine.probeBackoff = 0
      machine.asleepSinceMs = nil
      machine.scheduledProbeDelay = nil
      machine.isProbeDue = false
    case .connecting, .reconnecting:
      machine.phase = .connecting
      machine.mount = max(1, machine.mount)
      machine.detail = nil
    case .identifying:
      machine.phase = .identifying
      machine.mount = max(1, machine.mount)
    case .asleep:
      machine.phase = .asleep
      machine.detail = detail ?? "Asleep"
    case .unreachable:
      machine.phase = .unreachable
      machine.detail = detail
    case .refused:
      machine.phase = .refused
      machine.detail = detail ?? "Access refused"
    case .identityChanged:
      machine.phase = .identityChanged
      machine.detail = detail
    case .idle:
      machine.phase = .idle
      machine.detail = nil
    }
    machines[key] = machine
    publishSnapshots()
  }

  /// Demotes the previously current Mac into a non-current entry without tearing
  /// down its live session when already connected. Returns the entry's active
  /// mount version for stale-mount fencing.
  public func demoteToNonCurrent(
    _ key: GatewayEntryKey,
    connected: Bool,
    gatewayID: GatewayID?
  ) -> Int {
    guard var entry = state.entries[key] else { return 0 }
    cancelProbe(for: key)
    var machine = machines[key] ?? GatewayEntryState(gatewayID: entry.gatewayID)
    if let gatewayID {
      entry.gatewayID = gatewayID
      machine.gatewayID = gatewayID
    }
    if connected {
      machine.phase = .connected
      machine.again = true
      machine.mount = max(1, machine.mount)
      machine.detail = nil
      machine.probeBackoff = 0
      machine.asleepSinceMs = nil
      machine.scheduledProbeDelay = nil
      machine.isProbeDue = false
      entry.status = .connected
      lastConnectedAtMs[key] = nowMs()
    } else {
      machine.phase = .idle
      machine.detail = nil
      machine.scheduledProbeDelay = nil
      machine.isProbeDue = false
      entry.status = .idle
    }
    machines[key] = machine
    state.upsert(entry)
    publishSnapshots()
    return machine.mount
  }

  /// Marks `key` as connected and binds `gatewayID` only when genuinely known.
  public func markConnected(_ key: GatewayEntryKey, gatewayID: GatewayID? = nil) {
    syncCurrentStatus(.connected, gatewayID: gatewayID, detail: nil, for: key)
  }

  /// Marks `key` as idle/inactive so it no longer counts as a live session claimant.
  /// For non-current entries already in a non-active state (`.asleep`, `.unreachable`,
  /// `.refused`, `.identityChanged`), preserves that machine state and its probe timer.
  /// When `ifMount` is provided for a non-current entry, ignores stale retirements
  /// whose mount version no longer matches the entry's active mount.
  public func markInactive(_ key: GatewayEntryKey, ifMount: Int? = nil) {
    guard let entry = state.entries[key] else { return }
    let isCurrent = key == selectedLiveKey()
    if !isCurrent && !entry.status.isActiveSession {
      return
    }
    if !isCurrent, let ifMount, let machine = machines[key], machine.mount != ifMount {
      return
    }
    if isCurrent {
      cancelProbe(for: key)
      currentDetail = nil
    }
    state.updateStatus(.idle, for: key)
    if var machine = machines[key], isCurrent || machine.connectionState.isActiveSession {
      machine.phase = .idle
      machine.detail = nil
      machine.scheduledProbeDelay = nil
      machine.isProbeDue = false
      machines[key] = machine
    }
    publishSnapshots()
  }

  /// Returns other active entries that currently own the same `GatewayID` as `key`.
  public func activeClaimants(forSameGatewayAs key: GatewayEntryKey) -> [GatewayEntryKey] {
    guard let gatewayID = state.entries[key]?.gatewayID else { return [] }
    return state.entries.values
      .filter { $0.key != key && $0.gatewayID == gatewayID && $0.status.isActiveSession }
      .map(\.key)
      .sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
  }

  /// Admits `key` after its handshake reports `reported` (raw gateway ID string).
  /// Serialized by actor isolation so concurrent handshakes for the same ID admit
  /// at most one live session.
  public func admit(_ key: GatewayEntryKey, reported: String) -> Bool {
    guard let gatewayID = GatewayID(rawValue: reported) else { return false }
    return admit(key, reported: gatewayID)
  }

  /// Admits `key` after its handshake reports `reported`.
  ///
  /// Only other entries with an active/connecting session (`isActiveSession`)
  /// count as claimants; a closed idle entry is never a duplicate. Refusing a
  /// duplicate never deletes or unlinks any approved Mac record, and binds the
  /// collided `gatewayID` on the idle record so `canMount` prevents a re-dial loop
  /// while the active claimant remains live.
  public func admit(_ key: GatewayEntryKey, reported: GatewayID) -> Bool {
    guard var incoming = state.entries[key] else { return false }
    let hasActiveClaimant = state.entries.values.contains { other in
      other.key != key
        && other.gatewayID == reported
        && other.status.isActiveSession
    }
    if hasActiveClaimant {
      if incoming.gatewayID == nil {
        incoming.gatewayID = reported
      }
      incoming.status = .idle
      state.upsert(incoming)
      cancelProbe(for: key)
      if var machine = machines[key] {
        machine.phase = .idle
        if machine.gatewayID == nil {
          machine.gatewayID = reported
        }
        machine.detail = nil
        machine.scheduledProbeDelay = nil
        machine.isProbeDue = false
        machines[key] = machine
      }
      publishSnapshots()
      return false
    }

    if incoming.gatewayID == nil {
      incoming.gatewayID = reported
    }
    incoming.status = .connected
    state.upsert(incoming)
    if var machine = machines[key] {
      if machine.gatewayID == nil {
        machine.gatewayID = reported
      }
      if key == selectedLiveKey() {
        machine.phase = .connected
        machine.again = true
        machine.mount = max(1, machine.mount)
        machine.detail = nil
        machine.probeBackoff = 0
      }
      machines[key] = machine
    }
    lastConnectedAtMs[key] = nowMs()
    publishSnapshots()
    return true
  }

  /// Evaluates `GatewayConnectionPolicy` for all non-current entries and executes
  /// resulting machine effects (mount, close, probe).
  public func reconcilePolicy() async {
    let current = selectedLiveKey()
    let multiLiveActive =
      foreground
      && automaticConnectionEnabled
      && isAccountMac(current)

    var pendingActions: [(key: GatewayEntryKey, effect: GatewayEntryEffect)] = []

    if !multiLiveActive {
      let nonCurrentKeys = state.entries.keys
        .filter { $0 != current }
        .sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
      for key in nonCurrentKeys {
        cancelProbe(for: key)
        guard let machine = machines[key] else { continue }
        let step = GatewayEntryMachine.step(machine, .demand(.idle))
        machines[key] = step.state
        state.updateStatus(step.state.connectionState, for: key)
        for effect in step.effects {
          pendingActions.append((key, effect))
        }
      }
      publishSnapshots()
      await executeMountAndClose(pendingActions)
      return
    }

    let macKeys = state.entries.values
      .filter {
        if case .accountMac = $0.source { return true }
        return false
      }
      .map(\.key)
      .sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }

    var policyEntries: [GatewayPolicyEntry] = []
    for key in macKeys {
      guard let entry = state.entries[key] else { continue }
      if key == current {
        policyEntries.append(
          GatewayPolicyEntry(
            key: key,
            gatewayID: entry.gatewayID,
            status: entry.status,
            directoryUpdatedAtMs: directoryUpdatedAtMs[key]
          ))
      } else {
        let machine = machines[key] ?? GatewayEntryState(gatewayID: entry.gatewayID)
        if !state.canMount(key) && !machine.connectionState.isActiveSession {
          continue
        }
        policyEntries.append(
          GatewayPolicyEntry(
            key: key,
            gatewayID: entry.gatewayID,
            status: machine.connectionState,
            directoryUpdatedAtMs: directoryUpdatedAtMs[key],
            asleepSinceMs: machine.asleepSinceMs,
            probeBackoff: machine.probeBackoff,
            isProbeDue: machine.isProbeDue
          ))
      }
    }

    let demands = GatewayConnectionPolicy.decide(
      entries: policyEntries,
      foreground: true,
      cost: .unconstrained,
      focus: [],
      nowMs: nowMs()
    )

    for key in macKeys where key != current {
      guard let machine = machines[key] else { continue }
      let canMount = state.canMount(key) || machine.connectionState.isActiveSession
      let demand: GatewayDemand = canMount ? (demands[key] ?? .idle) : .idle
      let step = GatewayEntryMachine.step(machine, .demand(demand))
      machines[key] = step.state
      state.updateStatus(step.state.connectionState, for: key)
      for effect in step.effects {
        switch effect {
        case .probe(let delay, let token):
          scheduleProbe(for: key, after: delay, token: token)
        case .mount, .closeMount:
          if case .mount = effect { cancelProbe(for: key) }
          pendingActions.append((key, effect))
        case .retire, .remove:
          break
        }
      }
    }

    publishSnapshots()
    await executeMountAndClose(pendingActions)
  }

  /// Feeds a non-current store outcome event (`.connected`, `.lost`, `.away`,
  /// `.revoked`, `.wrongGateway`) into that entry's `GatewayEntryMachine`
  /// (enforcing the stale-mount fence) and reconciles policy.
  public func reportOutcome(key: GatewayEntryKey, event: GatewayEntryEvent) async {
    guard key != selectedLiveKey(), let machine = machines[key] else { return }
    let step = GatewayEntryMachine.step(machine, event)
    machines[key] = step.state
    state.updateStatus(step.state.connectionState, for: key)
    if case .connected(_, let gatewayID) = event, step.state.phase == .connected {
      if var entry = state.entries[key] {
        entry.gatewayID = gatewayID
        entry.status = .connected
        state.upsert(entry)
      }
      lastConnectedAtMs[key] = nowMs()
    }
    var pendingActions: [(key: GatewayEntryKey, effect: GatewayEntryEffect)] = []
    for effect in step.effects {
      switch effect {
      case .probe(let delay, let token):
        scheduleProbe(for: key, after: delay, token: token)
      case .mount, .closeMount:
        if case .mount = effect { cancelProbe(for: key) }
        pendingActions.append((key, effect))
      case .retire, .remove:
        break
      }
    }
    publishSnapshots()
    await executeMountAndClose(pendingActions)
    await reconcilePolicy()
  }

  /// Aborts an in-flight non-current mount that could not start dialing (e.g.
  /// automatic connection disabled, backgrounded, or missing link products) so
  /// the entry never stays stuck in `.connecting` holding a dial-cap slot.
  public func abortMount(key: GatewayEntryKey, mount: Int) async {
    guard key != selectedLiveKey(), let machine = machines[key],
      machine.mount == mount,
      machine.phase == .connecting || machine.phase == .identifying
    else { return }
    let step = GatewayEntryMachine.step(machine, .demand(.idle))
    machines[key] = step.state
    state.updateStatus(step.state.connectionState, for: key)
    publishSnapshots()
  }

  /// Marks a non-current entry connected when its mount succeeded without a
  /// reported `GatewayID` (e.g. `authenticatedSession` unavailable).
  public func reportConnectedWithoutID(key: GatewayEntryKey, mount: Int) async {
    guard key != selectedLiveKey(), var machine = machines[key],
      machine.mount == mount,
      machine.phase == .connecting || machine.phase == .identifying || machine.phase == .connected
    else { return }
    machine.phase = .connected
    machine.again = true
    machine.detail = nil
    machine.probeBackoff = 0
    machine.asleepSinceMs = nil
    machine.scheduledProbeDelay = nil
    machine.isProbeDue = false
    machines[key] = machine
    state.updateStatus(.connected, for: key)
    lastConnectedAtMs[key] = nowMs()
    publishSnapshots()
    await reconcilePolicy()
  }

  /// Delivers a directory sighting for `key` (from an account directory refresh).
  /// Wakes an asleep/unreachable non-current entry when the sighting is fresh
  /// and strictly newer than the last sighting and away timestamp.
  public func noteDirectorySighting(
    key: GatewayEntryKey,
    updatedAtMs: UInt64,
    nowMs explicitNowMs: UInt64? = nil
  ) async {
    guard state.entries[key] != nil else { return }
    directoryUpdatedAtMs[key] = updatedAtMs
    guard key != selectedLiveKey(), let machine = machines[key] else { return }
    let effectiveNow = explicitNowMs ?? nowMs()
    let step = GatewayEntryMachine.step(
      machine, .directorySighting(updatedAtMs: updatedAtMs, nowMs: effectiveNow))
    machines[key] = step.state
    state.updateStatus(step.state.connectionState, for: key)
    if step.state.phase == .idle {
      cancelProbe(for: key)
    }
    publishSnapshots()
    await reconcilePolicy()
  }

  /// Explicitly reconnects a non-current entry (unless it is `.refused`).
  public func pressReconnect(key: GatewayEntryKey) async {
    guard key != selectedLiveKey(), let machine = machines[key] else { return }
    let step = GatewayEntryMachine.step(machine, .pressReconnect)
    guard step.refused == nil else { return }
    cancelProbe(for: key)
    machines[key] = step.state
    state.updateStatus(step.state.connectionState, for: key)
    var pendingActions: [(key: GatewayEntryKey, effect: GatewayEntryEffect)] = []
    for effect in step.effects {
      if case .mount = effect {
        pendingActions.append((key, effect))
      } else if case .closeMount = effect {
        pendingActions.append((key, effect))
      }
    }
    publishSnapshots()
    await executeMountAndClose(pendingActions)
  }

  // MARK: - Helpers

  private func handleProbeDue(key: GatewayEntryKey, token: Int) async {
    if probeTasks[key]?.token == token {
      probeTasks.removeValue(forKey: key)
    }
    guard key != selectedLiveKey(), let machine = machines[key] else { return }
    let step = GatewayEntryMachine.step(machine, .probeDue(token: token))
    guard step.state != machine else { return }
    machines[key] = step.state
    state.updateStatus(step.state.connectionState, for: key)
    publishSnapshots()
    await reconcilePolicy()
  }

  private func scheduleProbe(for key: GatewayEntryKey, after delay: Duration, token: Int) {
    probeTasks[key]?.task.cancel()
    let sleep = probeSleep
    let task = Task { [weak self] in
      do {
        try await sleep(delay)
      } catch {
        return
      }
      guard !Task.isCancelled, let self else { return }
      await self.handleProbeDue(key: key, token: token)
    }
    probeTasks[key] = (token: token, task: task)
  }

  private func cancelProbe(for key: GatewayEntryKey) {
    probeTasks.removeValue(forKey: key)?.task.cancel()
  }

  private func cancelAllProbes() {
    for entry in probeTasks.values {
      entry.task.cancel()
    }
    probeTasks.removeAll()
  }

  private func executeMountAndClose(
    _ actions: [(key: GatewayEntryKey, effect: GatewayEntryEffect)]
  ) async {
    guard let mounting else { return }
    for (key, effect) in actions {
      switch effect {
      case .mount(let version):
        await mounting.mount(key: key, version: version)
      case .closeMount:
        await mounting.close(key: key)
      case .probe, .retire, .remove:
        break
      }
    }
  }

  private func ensureMachine(for key: GatewayEntryKey, gatewayID: GatewayID?) {
    if var existing = machines[key] {
      if let gatewayID, existing.gatewayID == nil {
        existing.gatewayID = gatewayID
        machines[key] = existing
      }
    } else {
      machines[key] = GatewayEntryState(gatewayID: gatewayID)
    }
  }

  private func isAccountMac(_ key: GatewayEntryKey?) -> Bool {
    guard let key, let entry = state.entries[key] else { return false }
    if case .accountMac = entry.source { return true }
    return false
  }

  private func selectedLiveKey() -> GatewayEntryKey? {
    if let fixedAddressKey, state.entries[fixedAddressKey] != nil {
      return fixedAddressKey
    }
    if let explicitSelectedKey, state.entries[explicitSelectedKey] != nil {
      return explicitSelectedKey
    }
    // Today's WayIn precedence: organization first, then current Mac.
    if let organizationKey, state.entries[organizationKey] != nil {
      return organizationKey
    }
    if let currentDesktopID {
      let key = GatewayEntryKey(currentDesktopID)
      if state.entries[key] != nil {
        return key
      }
    }
    return state.entries.values
      .filter {
        if case .accountMac = $0.source { return true }
        return false
      }
      .sorted { $0.key.rawValue.uuidString < $1.key.rawValue.uuidString }
      .first?.key
  }

  private func removeEntry(_ key: GatewayEntryKey) {
    cancelProbe(for: key)
    state.remove(key)
    machines.removeValue(forKey: key)
    directoryUpdatedAtMs.removeValue(forKey: key)
    lastConnectedAtMs.removeValue(forKey: key)
    if explicitSelectedKey == key { explicitSelectedKey = nil }
    if organizationKey == key { organizationKey = nil }
    if fixedAddressKey == key { fixedAddressKey = nil }
  }

  private func buildSnapshots() -> [GatewaySnapshot] {
    let current = selectedLiveKey()
    return state.entries.values
      .map { entry in
        let detail = entry.key == current ? currentDetail : machines[entry.key]?.detail
        return GatewaySnapshot(
          key: entry.key,
          gatewayID: entry.gatewayID,
          label: entry.source.defaultLabel,
          kind: entry.source.kind,
          status: entry.status,
          detail: detail,
          lastConnectedAtMs: lastConnectedAtMs[entry.key]
        )
      }
      .sorted { $0.key.rawValue.uuidString < $1.key.rawValue.uuidString }
  }

  private func publishSnapshots() {
    guard !snapshotContinuations.isEmpty else { return }
    let current = buildSnapshots()
    for continuation in snapshotContinuations.values {
      continuation.yield(current)
    }
  }

  private func removeSnapshotContinuation(_ token: UUID) {
    snapshotContinuations.removeValue(forKey: token)
  }
}
