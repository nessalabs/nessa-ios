import Foundation
import Observation

/// Weak bridge from `GatewayRegistry` to `@MainActor GatewaysViewModel` so the
/// registry can mount and close non-current stores without a retain cycle.
private final class WeakGatewayMounting: GatewayMounting, @unchecked Sendable {
  private weak var owner: GatewaysViewModel?

  init(owner: GatewaysViewModel) {
    self.owner = owner
  }

  func mount(key: GatewayEntryKey, version: Int) async {
    await owner?.mountNonCurrent(key: key, version: version)
  }

  func close(key: GatewayEntryKey) async {
    await owner?.closeNonCurrent(key: key)
  }
}

/// Aggregate presentation owner holding one `MessagesViewModel` (and matching
/// `TasksViewModel`) per registered gateway, backed by `GatewayRegistry`.
///
/// The current store retains its slice-4 lifecycle (`ConnectionRecovery`,
/// `resumeConnection`/`suspendConnection`, automatic-connection preference,
/// Disconnect/Connect, and `reconnectLinked`). Non-current approved Macs are
/// driven in the foreground by `GatewayRegistry` + `GatewayEntryMachine` +
/// `GatewayConnectionPolicy` (2-dial cap, probe backoff, stale-mount fence,
/// dial timeout, and directory sightings). Per-entry `watchInbox` and
/// `watchReviews` loops run for every live entry and restart on each entry's
/// `connectionRevision`.
@Observable
@MainActor
public final class GatewaysViewModel {
  struct Slot {
    var snapshot: GatewaySnapshot
    var source: GatewaySource
    let store: MessagesViewModel
    let tasks: TasksViewModel
  }

  private struct SlotTasks {
    var mountVersion: Int = 0
    var mountTask: Task<Void, Never>?
    var timeoutTask: Task<Void, Never>?
    var watchRevision: Int = -1
    var inboxWatchTask: Task<Void, Never>?
    var reviewsWatchTask: Task<Void, Never>?
    var tasksWatchRevision: Int = -1
    var tasksWatchScope: Int = -1
    var tasksAbilitiesRevision: Int = -1
    var tasksAbilitiesTask: Task<Void, Never>?
    var tasksWatchTask: Task<Void, Never>?
  }

  public static let filterPreferenceKey = "nessa.computers.filter"
  public static let lastUsedPreferenceKey = "nessa.computers.lastUsed"

  private let registry: GatewayRegistry
  @ObservationIgnored private let linkedProducts: (any LinkedProductOpening)?
  @ObservationIgnored private let hostedProducts: (any HostedProductOpening)?
  @ObservationIgnored private let preferences: (any ChatPreferences)?
  @ObservationIgnored private let storeFactory:
    @MainActor (
      GatewaySource,
      (@Sendable (String) async -> Bool)?,
      (@Sendable () async -> Void)?
    ) -> MessagesViewModel
  @ObservationIgnored private let tasksFactory: @MainActor (MessagesViewModel) -> TasksViewModel
  @ObservationIgnored private let dialTimeout: Duration
  @ObservationIgnored private let nowMs: @Sendable () -> UInt64
  @ObservationIgnored private var wired = false
  @ObservationIgnored private var snapshotObserverTask: Task<Void, Never>?
  @ObservationIgnored private var coordinationOps: Task<Void, Never>?
  @ObservationIgnored private var instance = ""
  @ObservationIgnored private var fixedCredential = ""
  @ObservationIgnored private var foreground = true
  @ObservationIgnored private var coordinating = false
  @ObservationIgnored private var fallbackWatchRevision = -1
  @ObservationIgnored private var fallbackInboxWatchTask: Task<Void, Never>?
  @ObservationIgnored private var fallbackReviewsWatchTask: Task<Void, Never>?
  @ObservationIgnored private var fallbackTasksWatchRevision = -1
  @ObservationIgnored private var fallbackTasksWatchScope = -1
  @ObservationIgnored private var fallbackTasksAbilitiesRevision = -1
  @ObservationIgnored private var fallbackTasksAbilitiesTask: Task<Void, Never>?
  @ObservationIgnored private var fallbackTasksWatchTask: Task<Void, Never>?
  @ObservationIgnored private var slotTasks: [GatewayEntryKey: SlotTasks] = [:]
  @ObservationIgnored var mergedCaches = MergedListCaches()

  var slots: [GatewayEntryKey: Slot] = [:]
  let fallbackStore: MessagesViewModel
  let fallbackTasks: TasksViewModel
  public private(set) var currentKey: GatewayEntryKey?
  public private(set) var snapshots: [GatewaySnapshot] = []
  public private(set) var filter: ComputerFilter
  public private(set) var lastUsedComputer: GatewayID?
  public private(set) var tasksVisible = false

  init(
    registry: GatewayRegistry,
    linkedProducts: (any LinkedProductOpening)? = nil,
    hostedProducts: (any HostedProductOpening)? = nil,
    preferences: (any ChatPreferences)? = nil,
    dialTimeout: Duration = .seconds(30),
    nowMs: @escaping @Sendable () -> UInt64 = {
      UInt64(Date().timeIntervalSince1970 * 1000)
    },
    storeFactory: @escaping @MainActor (
      GatewaySource,
      (@Sendable (String) async -> Bool)?,
      (@Sendable () async -> Void)?
    ) -> MessagesViewModel,
    tasksFactory: (@MainActor (MessagesViewModel) -> TasksViewModel)? = nil
  ) {
    let resolvedTasksFactory: @MainActor (MessagesViewModel) -> TasksViewModel =
      tasksFactory ?? { store in
        let gateway = store.service.repository as? any NessaTaskGateway
        return TasksViewModel(service: gateway.map { TasksService(gateway: $0) })
      }
    self.registry = registry
    self.linkedProducts = linkedProducts
    self.hostedProducts = hostedProducts
    self.preferences = preferences
    self.filter = ComputerFilter.parse(preferences?.strings(forKey: Self.filterPreferenceKey)?.first)
    self.lastUsedComputer = preferences?.strings(forKey: Self.lastUsedPreferenceKey)?.first
      .flatMap(GatewayID.init(rawValue:))
    self.dialTimeout = dialTimeout
    self.nowMs = nowMs
    self.storeFactory = storeFactory
    self.tasksFactory = resolvedTasksFactory
    let fallback = storeFactory(.address(""), nil, nil)
    self.fallbackStore = fallback
    self.fallbackTasks = resolvedTasksFactory(fallback)
    fallback.onConnectionStateChanged = { [weak self] in
      self?.syncFallbackWatches()
    }
    fallback.onAutomaticConnectionChanged = { [weak self] enabled in
      self?.handleAutomaticConnectionChanged(enabled)
    }
  }

  deinit {
    snapshotObserverTask?.cancel()
    fallbackInboxWatchTask?.cancel()
    fallbackReviewsWatchTask?.cancel()
    fallbackTasksAbilitiesTask?.cancel()
    fallbackTasksWatchTask?.cancel()
    for tasks in slotTasks.values {
      tasks.mountTask?.cancel()
      tasks.timeoutTask?.cancel()
      tasks.inboxWatchTask?.cancel()
      tasks.reviewsWatchTask?.cancel()
      tasks.tasksAbilitiesTask?.cancel()
      tasks.tasksWatchTask?.cancel()
    }
  }

  /// The active gateway's `MessagesViewModel`, or the fallback store when no
  /// gateway is currently active.
  public var current: MessagesViewModel {
    if let currentKey, let slot = slots[currentKey] {
      return slot.store
    }
    return fallbackStore
  }

  /// The active gateway's `TasksViewModel`, backed by `current`'s own client.
  public var currentTasks: TasksViewModel {
    if let currentKey, let slot = slots[currentKey] {
      return slot.tasks
    }
    return fallbackTasks
  }

  /// Changes whenever the active gateway or its delivery scope changes, so
  /// navigation and per-scope views can reset cleanly.
  public var activeScopeToken: String {
    let keyPart = currentKey?.description ?? "fallback"
    return "\(keyPart):\(current.deliveryScopeRevision)"
  }

  /// Changes whenever the active gateway, its delivery scope, or its
  /// `connectionRevision` changes, so task watches restart identically to
  /// `.task(id: store.connectionRevision)`.
  public var activeConnectionToken: String {
    "\(activeScopeToken):\(current.connectionRevision)"
  }

  /// Looks up a per-gateway snapshot by its registry entry key.
  public func snapshot(for key: GatewayEntryKey) -> GatewaySnapshot? {
    snapshots.first { $0.key == key } ?? slots[key]?.snapshot
  }

  /// Looks up a per-gateway store by its registry entry key.
  public func store(for key: GatewayEntryKey) -> MessagesViewModel? {
    slots[key]?.store
  }

  /// Looks up a per-gateway store by its learned `GatewayID` (or stand-in entry/fallback ID).
  public func store(for gatewayID: GatewayID) -> MessagesViewModel? {
    destination(for: gatewayID)?.store
  }

  /// Looks up a per-gateway tasks view model by its registry entry key.
  public func tasks(for key: GatewayEntryKey) -> TasksViewModel? {
    slots[key]?.tasks
  }

  /// Looks up a per-gateway tasks view model by its `GatewayID`.
  public func tasks(for gatewayID: GatewayID) -> TasksViewModel? {
    destination(for: gatewayID)?.tasks
  }

  /// Sets whether a Tasks screen (the Tasks list or a Task detail page) is currently visible.
  /// Every live computer's `TasksViewModel` follows its task feed while and only while visible.
  public func setTasksVisible(_ visible: Bool) {
    guard tasksVisible != visible else { return }
    tasksVisible = visible
    syncAllTaskWatches()
  }

  /// Updates and persists the computer filter for this phone. Stand-in IDs are rejected.
  public func setFilter(_ newFilter: ComputerFilter) {
    if case .one(let gatewayID) = newFilter, gatewayID.isStandIn {
      return
    }
    filter = newFilter
    preferences?.save([newFilter.serialized], forKey: Self.filterPreferenceKey)
  }

  /// Updates and persists the last-used computer for starting new chats. Stand-in IDs are rejected.
  public func setLastUsedComputer(_ gatewayID: GatewayID?) {
    if let gatewayID {
      guard !gatewayID.isStandIn else { return }
      lastUsedComputer = gatewayID
      preferences?.save([gatewayID.rawValue], forKey: Self.lastUsedPreferenceKey)
    } else {
      lastUsedComputer = nil
      preferences?.remove(forKey: Self.lastUsedPreferenceKey)
    }
  }

  /// Ensures `GatewayRegistry`'s mounting port and snapshot stream are wired.
  private func ensureWired() async {
    guard !wired else { return }
    wired = true
    await registry.setMounting(WeakGatewayMounting(owner: self))
    let stream = await registry.snapshots()
    snapshotObserverTask?.cancel()
    snapshotObserverTask = Task { @MainActor [weak self] in
      for await updated in stream {
        guard let self, !Task.isCancelled else { return }
        self.applySnapshots(updated)
      }
    }
  }

  // MARK: - Coordination

  /// Synchronizes the registry with the approved Macs and organization, enters
  /// or adopts the current store, and reconciles policy so every approved Mac
  /// stays live in the foreground (up to the 2-dial cap).
  public func sync(
    desktops: [LinkedDesktop],
    currentDesktopID: UUID?,
    organization: HostedOrganization?,
    instance: String,
    savedAddress: String = "",
    made: WayIn? = nil,
    asked: Bool = false
  ) async {
    var entered: (key: GatewayEntryKey?, store: MessagesViewModel)?
    await serially {
      await self.ensureWired()
      self.instance = instance
      let effectiveOrganization = self.hostedProducts == nil ? nil : organization
      let effectiveDesktops = self.linkedProducts == nil ? [] : desktops
      let removedKeys = await self.registry.sync(
        desktops: effectiveDesktops,
        currentDesktopID: currentDesktopID,
        organization: effectiveOrganization
      )
      await self.deactivateAndDropSlots(removedKeys)

      let targetKey = await self.registry.activeKey()
      let targetEntry: GatewayRegistryEntry?
      if let targetKey {
        targetEntry = await self.registry.entry(for: targetKey)
      } else {
        targetEntry = nil
      }

      self.coordinating = true
      defer { self.coordinating = false }
      await self.transitionCurrent(to: targetKey, targetEntry: targetEntry)
      self.currentKey = targetKey

      if let targetKey, let entry = targetEntry {
        let slot = self.ensureSlot(for: targetKey, entry: entry)
        self.cancelMountTasks(for: targetKey)
        slot.store.suppressLocalRecovery = false
        let way = self.wayIn(for: entry.source)
        let explicit = asked || made?.names(way) == true
        if explicit {
          slot.store.enableAutomaticConnection()
        } else {
          slot.store.reloadAutomaticConnectionPreference()
        }
        await self.registry.setAutomaticConnectionEnabled(
          slot.store.automaticConnectionEnabled, reconcile: false)
        if self.foreground {
          slot.store.markForeground()
        } else {
          await slot.store.suspendConnection()
        }
        if self.foreground, slot.store.connected, case .accountMac = entry.source {
          await slot.store.adoptLiveRoute(
            way,
            address: savedAddress,
            instance: instance,
            hosted: self.hostedProducts,
            linked: self.linkedProducts
          )
          await self.syncCurrentStatus(for: targetKey, store: slot.store)
        } else {
          await slot.store.enter(
            way,
            address: savedAddress,
            instance: instance,
            hosted: self.hostedProducts,
            linked: self.linkedProducts,
            explicit: explicit
          )
          if self.foreground {
            entered = (targetKey, slot.store)
            if !slot.store.connected && slot.store.isConnecting {
              await self.registry.syncCurrentStatus(.connecting, for: targetKey)
            }
          }
        }
        self.syncWatches(for: targetKey)
      } else {
        let explicit = asked || made?.names(.saved) == true
        if explicit {
          self.fallbackStore.enableAutomaticConnection()
        } else {
          self.fallbackStore.reloadAutomaticConnectionPreference()
        }
        await self.registry.setAutomaticConnectionEnabled(
          self.fallbackStore.automaticConnectionEnabled, reconcile: false)
        if self.foreground {
          self.fallbackStore.markForeground()
        } else {
          await self.fallbackStore.suspendConnection()
        }
        await self.fallbackStore.enter(
          .saved,
          address: savedAddress,
          instance: instance,
          hosted: self.hostedProducts,
          linked: self.linkedProducts,
          explicit: explicit
        )
        if self.foreground {
          entered = (nil, self.fallbackStore)
        }
        self.syncFallbackWatches()
      }

      await self.registry.reconcilePolicy()
      self.applySnapshots(await self.registry.currentSnapshots())
    }

    if let (key, store) = entered {
      await store.settled()
      if let key, currentKey == key {
        await syncCurrentStatus(for: key, store: store)
        syncWatches(for: key)
      } else if key == nil {
        syncFallbackWatches()
      }
      await registry.reconcilePolicy()
      applySnapshots(await registry.currentSnapshots())
    }
  }

  /// Connects to a fixed `.address` gateway (development or launch connection),
  /// respecting `automaticConnectionEnabled` identically to `store.connect(..., automatically: true)`.
  public func connectAddress(
    _ address: String,
    credential: String,
    instance: String
  ) async {
    var target: (key: GatewayEntryKey, store: MessagesViewModel)?
    await serially {
      await self.ensureWired()
      self.instance = instance
      self.fixedCredential = credential
      let removedKeys = await self.registry.sync(
        desktops: [],
        currentDesktopID: nil,
        organization: nil,
        fixedAddress: address
      )
      await self.deactivateAndDropSlots(removedKeys)

      let targetKey = await self.registry.activeKey()
      let targetEntry: GatewayRegistryEntry?
      if let targetKey {
        targetEntry = await self.registry.entry(for: targetKey)
      } else {
        targetEntry = nil
      }
      self.coordinating = true
      defer { self.coordinating = false }
      await self.transitionCurrent(to: targetKey, targetEntry: targetEntry)
      self.currentKey = targetKey

      if let targetKey, let entry = targetEntry {
        let slot = self.ensureSlot(for: targetKey, entry: entry)
        slot.store.suppressLocalRecovery = false
        slot.store.reloadAutomaticConnectionPreference()
        if self.foreground {
          slot.store.markForeground()
          target = (targetKey, slot.store)
        } else {
          await slot.store.suspendConnection()
        }
      }
      self.applySnapshots(await self.registry.currentSnapshots())
    }

    if let (key, store) = target {
      await store.connect(
        address: address, credential: credential, instance: instance, automatically: true)
      if currentKey == key {
        await syncCurrentStatus(for: key, store: store)
        syncWatches(for: key)
      }
      applySnapshots(await registry.currentSnapshots())
    }
  }

  /// Explicitly selects a registered gateway entry to be the current entry.
  /// When switching between approved Macs, the previously current Mac stays
  /// live as a non-current entry without teardown.
  public func select(_ key: GatewayEntryKey) async {
    var entered: (key: GatewayEntryKey, store: MessagesViewModel)?
    await serially {
      await self.ensureWired()
      await self.registry.select(key)
      let targetKey = await self.registry.activeKey()
      let targetEntry: GatewayRegistryEntry?
      if let targetKey {
        targetEntry = await self.registry.entry(for: targetKey)
      } else {
        targetEntry = nil
      }
      self.coordinating = true
      defer { self.coordinating = false }
      await self.transitionCurrent(to: targetKey, targetEntry: targetEntry)
      self.currentKey = targetKey

      if let targetKey, let entry = targetEntry {
        let slot = self.ensureSlot(for: targetKey, entry: entry)
        self.cancelMountTasks(for: targetKey)
        slot.store.suppressLocalRecovery = false
        slot.store.enableAutomaticConnection()
        await self.registry.setAutomaticConnectionEnabled(true, reconcile: false)
        if self.foreground {
          slot.store.markForeground()
          switch entry.source {
          case .accountMac:
            let way = self.wayIn(for: entry.source)
            if slot.store.connected {
              await slot.store.adoptLiveRoute(
                way,
                address: "",
                instance: self.instance,
                hosted: self.hostedProducts,
                linked: self.linkedProducts
              )
              await self.syncCurrentStatus(for: targetKey, store: slot.store)
            } else {
              await slot.store.enter(
                way,
                address: "",
                instance: self.instance,
                hosted: self.hostedProducts,
                linked: self.linkedProducts,
                explicit: true
              )
              entered = (targetKey, slot.store)
              if !slot.store.connected && slot.store.isConnecting {
                await self.registry.syncCurrentStatus(.connecting, for: targetKey)
              }
            }
          case .organization:
            let way = self.wayIn(for: entry.source)
            await slot.store.enter(
              way,
              address: "",
              instance: self.instance,
              hosted: self.hostedProducts,
              linked: self.linkedProducts,
              explicit: true
            )
            entered = (targetKey, slot.store)
          case .address(let address):
            await slot.store.connect(
              address: address, credential: self.fixedCredential, instance: self.instance,
              automatically: false)
            entered = (targetKey, slot.store)
          }
        } else {
          await slot.store.suspendConnection()
        }
        self.syncWatches(for: targetKey)
      }
      await self.registry.reconcilePolicy()
      self.applySnapshots(await self.registry.currentSnapshots())
    }

    if let (key, store) = entered {
      await store.settled()
      if currentKey == key {
        await syncCurrentStatus(for: key, store: store)
        syncWatches(for: key)
      }
      await registry.reconcilePolicy()
      applySnapshots(await registry.currentSnapshots())
    }
  }

  /// Updates app foreground state: backgrounding suspends all stores and cancels
  /// all watch/mount/probe tasks; foregrounding resumes the current store via
  /// `resumeConnection()` and resumes non-current Macs via `GatewayConnectionPolicy`.
  public func setForeground(_ active: Bool) async {
    await serially {
      await self.ensureWired()
      guard self.foreground != active else { return }
      self.coordinating = true
      defer { self.coordinating = false }
      self.foreground = active
      if active {
        self.current.reloadAutomaticConnectionPreference()
        await self.registry.setAutomaticConnectionEnabled(
          self.current.automaticConnectionEnabled, reconcile: false)
        self.current.resumeConnection()
        if let key = self.currentKey, let slot = self.slots[key] {
          if !slot.store.connected && slot.store.isConnecting {
            await self.registry.syncCurrentStatus(.reconnecting, for: key)
          }
        }
        await self.registry.setForeground(true)
      } else {
        for key in Array(self.slots.keys) {
          self.cancelMountTasks(for: key)
          self.cancelWatchTasks(for: key)
        }
        self.cancelFallbackWatches()
        await self.registry.setForeground(false)
        for (_, slot) in self.slots {
          await slot.store.suspendConnection()
        }
        await self.fallbackStore.suspendConnection()
      }
      self.applySnapshots(await self.registry.currentSnapshots())
    }
  }

  /// Explicitly reconnects the active gateway entry.
  public func reconnectCurrent() async {
    await ensureWired()
    if let key = currentKey, let slot = slots[key] {
      switch slot.source {
      case .accountMac, .organization:
        await slot.store.reconnectLinked()
        await slot.store.settled()
      case .address:
        await slot.store.reconnectSavedConnection()
      }
      if currentKey == key {
        await syncCurrentStatus(for: key, store: slot.store)
        syncWatches(for: key)
      }
    } else {
      await fallbackStore.reconnectSavedConnection()
      syncFallbackWatches()
    }
    await registry.reconcilePolicy()
    applySnapshots(await registry.currentSnapshots())
  }

  /// Explicitly reconnects any approved gateway entry (current or non-current).
  public func reconnect(_ key: GatewayEntryKey) async {
    await ensureWired()
    if key == currentKey {
      await reconnectCurrent()
      return
    }
    await registry.pressReconnect(key: key)
    applySnapshots(await registry.currentSnapshots())
  }

  /// Delivers `.directorySighting(updatedAtMs:nowMs:)` for every approved Mac
  /// matched by `nativeKey` (or legacy `gateway`) when the account directory refreshes.
  public func noteDirectoryRefresh(_ macs: [CloudMac], nowMs explicitNowMs: UInt64? = nil) async {
    await ensureWired()
    let currentSnapshots = await registry.currentSnapshots()
    for mac in macs where mac.updatedAtMs > 0 {
      let sightingMs = UInt64(mac.updatedAtMs)
      for snapshot in currentSnapshots {
        guard let entry = await registry.entry(for: snapshot.key),
          case .accountMac(let desktop) = entry.source,
          (desktop.nativeKey ?? desktop.gateway) == mac.id
        else { continue }
        await registry.noteDirectorySighting(
          key: snapshot.key, updatedAtMs: sightingMs, nowMs: explicitNowMs)
      }
    }
    applySnapshots(await registry.currentSnapshots())
  }

  /// Ensures a store slot exists for a registered key (used by tests exercising
  /// concurrent or duplicate handshakes against a non-current entry).
  func ensureStore(for key: GatewayEntryKey) async -> MessagesViewModel? {
    guard let entry = await registry.entry(for: key) else { return nil }
    return ensureSlot(for: key, entry: entry).store
  }

  // MARK: - GatewayMounting (non-current entries)

  func mountNonCurrent(key: GatewayEntryKey, version: Int) async {
    guard key != currentKey else { return }
    guard foreground else {
      await registry.abortMount(key: key, mount: version)
      return
    }
    guard let entry = await registry.entry(for: key),
      case .accountMac(let desktop) = entry.source,
      let linkedProducts
    else {
      await registry.abortMount(key: key, mount: version)
      return
    }

    let slot = ensureSlot(for: key, entry: entry)
    slot.store.suppressLocalRecovery = true
    slot.store.reloadAutomaticConnectionPreference()
    guard slot.store.automaticConnectionEnabled else {
      await registry.abortMount(key: key, mount: version)
      return
    }
    slot.store.markForeground()

    cancelMountTasks(for: key)
    var state = slotTasks[key] ?? SlotTasks()
    state.mountVersion = version
    slotTasks[key] = state

    let expectedGatewayID = entry.gatewayID
    let dialTimeout = self.dialTimeout
    let surfaceInstance = self.instance
    let store = slot.store

    let timeoutTask = Task { @MainActor [weak self] in
      do {
        try await Task.sleep(for: dialTimeout)
      } catch {
        return
      }
      guard !Task.isCancelled, let self else { return }
      guard self.currentKey != key, self.slotTasks[key]?.mountVersion == version, !store.connected
      else { return }
      self.slotTasks[key]?.mountTask?.cancel()
      self.slotTasks[key]?.mountTask = nil
      await self.registry.reportOutcome(
        key: key, event: .lost(mount: version, failure: .other("Timed out"), atMs: nil))
    }

    let mountTask = Task { @MainActor [weak self] in
      defer {
        timeoutTask.cancel()
        if let self, self.slotTasks[key]?.mountVersion == version {
          self.slotTasks[key]?.timeoutTask = nil
          self.slotTasks[key]?.mountTask = nil
        }
      }
      var unwanted = false
      await store.connectLinked(
        desktop,
        instance: surfaceInstance,
        products: linkedProducts,
        automatically: true,
        stillWanted: { [weak self] in
          guard let self else { return false }
          // Re-read the shared preference so a Disconnect since this mount
          // began stops the dial.
          store.reloadAutomaticConnectionPreference()
          let wanted =
            store.automaticConnectionEnabled && self.foreground && self.currentKey != key
            && self.slotTasks[key]?.mountVersion == version
          if !wanted { unwanted = true }
          return wanted
        }
      )
      guard !Task.isCancelled, let self else { return }
      guard self.currentKey != key, self.slotTasks[key]?.mountVersion == version else { return }
      if unwanted, !store.connected {
        await self.registry.abortMount(key: key, mount: version)
        self.applySnapshots(await self.registry.currentSnapshots())
        return
      }

      if store.connected {
        if let rawID = store.connectedGatewayID, let gwID = GatewayID(rawValue: rawID) {
          if let expectedGatewayID, expectedGatewayID != gwID {
            await self.registry.reportOutcome(
              key: key, event: .wrongGateway(mount: version, reported: gwID))
          } else {
            await self.registry.reportOutcome(
              key: key, event: .connected(mount: version, gatewayID: gwID))
          }
        } else {
          await self.registry.reportConnectedWithoutID(key: key, mount: version)
        }
        self.syncWatches(for: key)
      } else if store.admissionRefused {
        // `admit` already marked this duplicate entry idle and bound its collided gatewayID.
        await self.registry.reconcilePolicy()
      } else if store.accessRevoked {
        await self.registry.reportOutcome(key: key, event: .revoked(mount: version))
      } else if let failure = store.lastLinkFailure {
        switch failure {
        case .away:
          await self.registry.reportOutcome(
            key: key, event: .away(mount: version, atMs: self.nowMs()))
        case .denied, .introductionRefused:
          await self.registry.reportOutcome(key: key, event: .revoked(mount: version))
        default:
          await self.registry.reportOutcome(
            key: key, event: .lost(mount: version, failure: failure, atMs: nil))
        }
      } else {
        let detail = store.error ?? "Unreachable"
        await self.registry.reportOutcome(
          key: key, event: .lost(mount: version, failure: .other(detail), atMs: nil))
      }
    }

    slotTasks[key]?.timeoutTask = timeoutTask
    slotTasks[key]?.mountTask = mountTask
  }

  func closeNonCurrent(key: GatewayEntryKey) async {
    guard key != currentKey else { return }
    cancelMountTasks(for: key)
    cancelWatchTasks(for: key)
    if let slot = slots[key] {
      await slot.store.suspendConnection()
    }
  }

  // MARK: - Helpers

  private func serially(_ operation: @escaping @MainActor () async -> Void) async {
    let previous = coordinationOps
    let next = Task { @MainActor in
      await previous?.value
      await operation()
    }
    coordinationOps = next
    await next.value
  }

  private func ensureSlot(for key: GatewayEntryKey, entry: GatewayRegistryEntry) -> Slot {
    if var existing = slots[key] {
      existing.source = entry.source
      slots[key] = existing
      return existing
    }
    let registry = self.registry
    let created = storeFactory(
      entry.source,
      { reported in
        await registry.admit(key, reported: reported)
      },
      { [weak self] in
        await self?.handleConnectionRetired(for: key)
      }
    )
    created.suppressLocalRecovery = (key != currentKey)
    created.onConnectionStateChanged = { [weak self] in
      self?.handleStoreConnectionStateChanged(for: key)
    }
    created.onAutomaticConnectionChanged = { [weak self] enabled in
      self?.handleAutomaticConnectionChanged(enabled)
    }
    created.onManagedConnectionLost = { [weak self] failure, revoked in
      self?.handleManagedConnectionLost(for: key, failure: failure, revoked: revoked)
    }
    let tasks = tasksFactory(created)
    let snapshot = GatewaySnapshot(
      key: key,
      gatewayID: entry.gatewayID,
      label: entry.source.defaultLabel,
      kind: entry.source.kind,
      status: entry.status
    )
    let slot = Slot(
      snapshot: snapshot,
      source: entry.source,
      store: created,
      tasks: tasks
    )
    slots[key] = slot
    return slot
  }

  private func handleStoreConnectionStateChanged(for key: GatewayEntryKey) {
    syncWatches(for: key)
    guard !coordinating, key == currentKey, let slot = slots[key] else { return }
    let store = slot.store
    Task { @MainActor [weak self] in
      guard let self, !self.coordinating, self.currentKey == key else { return }
      await self.syncCurrentStatus(for: key, store: store)
      await self.registry.reconcilePolicy()
      self.applySnapshots(await self.registry.currentSnapshots())
    }
  }

  // Never dropped while coordinating: a Disconnect or revocation that lands
  // mid-sync must still reach the registry.
  private func handleAutomaticConnectionChanged(_ enabled: Bool) {
    Task { @MainActor [weak self] in
      guard let self else { return }
      await self.registry.setAutomaticConnectionEnabled(enabled)
      self.applySnapshots(await self.registry.currentSnapshots())
    }
  }

  private func handleConnectionRetired(for key: GatewayEntryKey) async {
    if let slot = slots[key], slot.store.connected || slot.store.isConnecting {
      return
    }
    let mountVersion = slotTasks[key]?.mountVersion
    await registry.markInactive(key, ifMount: key == currentKey ? nil : mountVersion)
  }

  private func handleManagedConnectionLost(
    for key: GatewayEntryKey,
    failure: DesktopLinkFailure,
    revoked: Bool
  ) {
    guard key != currentKey, slots[key] != nil else { return }
    let version = slotTasks[key]?.mountVersion ?? 0
    Task { @MainActor [weak self] in
      guard let self, self.currentKey != key else { return }
      if revoked {
        await self.registry.reportOutcome(key: key, event: .revoked(mount: version))
      } else if failure == .away {
        await self.registry.reportOutcome(
          key: key, event: .away(mount: version, atMs: self.nowMs()))
      } else {
        await self.registry.reportOutcome(
          key: key, event: .lost(mount: version, failure: failure, atMs: nil))
      }
      self.applySnapshots(await self.registry.currentSnapshots())
    }
  }

  private func transitionCurrent(
    to targetKey: GatewayEntryKey?,
    targetEntry: GatewayRegistryEntry?
  ) async {
    let targetIsMac: Bool
    if case .accountMac = targetEntry?.source {
      targetIsMac = true
    } else {
      targetIsMac = false
    }

    if let targetKey, targetIsMac {
      // If switching to a Mac that collided with another active claimant for the
      // same gatewayID (e.g. two records for the same Mac), suspend the claimant
      // first so the selected Mac can be admitted cleanly.
      let claimants = await registry.activeClaimants(forSameGatewayAs: targetKey)
      for claimant in claimants {
        cancelMountTasks(for: claimant)
        cancelWatchTasks(for: claimant)
        if let slot = slots[claimant] {
          await slot.store.deactivateRoute()
        }
        await registry.markInactive(claimant)
      }
    }

    if let previousKey = currentKey, previousKey != targetKey, let oldSlot = slots[previousKey] {
      let previousIsMac: Bool
      if case .accountMac = oldSlot.source {
        previousIsMac = true
      } else {
        previousIsMac = false
      }

      if previousIsMac && targetIsMac && foreground {
        // Switching between approved Macs keeps the previously current Mac live
        // as a non-current entry (no teardown when already connected).
        oldSlot.store.suppressLocalRecovery = true
        await oldSlot.store.demoteFromCurrentRoute()
        let gwID = oldSlot.store.connectedGatewayID.flatMap(GatewayID.init(rawValue:))
        let mountVersion = await registry.demoteToNonCurrent(
          previousKey, connected: oldSlot.store.connected, gatewayID: gwID)
        var tasks = slotTasks[previousKey] ?? SlotTasks()
        tasks.mountVersion = mountVersion
        slotTasks[previousKey] = tasks
      } else {
        cancelMountTasks(for: previousKey)
        cancelWatchTasks(for: previousKey)
        await oldSlot.store.deactivateRoute()
        await registry.markInactive(previousKey)
      }
    } else if currentKey == nil, targetKey != nil {
      cancelFallbackWatches()
      await fallbackStore.deactivateRoute()
    }

    if !targetIsMac {
      // Organization / fixed address / fallback keep slice-4 single-live precedence
      // until slice 9 introduces organization concurrency.
      for (key, slot) in slots where key != targetKey {
        cancelMountTasks(for: key)
        cancelWatchTasks(for: key)
        if slot.store.connected || slot.store.busy || slot.store.reconnecting {
          await slot.store.deactivateRoute()
          await registry.markInactive(key)
        }
      }
    }

    if targetKey != nil,
      fallbackStore.connected || fallbackStore.busy || fallbackStore.reconnecting
    {
      cancelFallbackWatches()
      await fallbackStore.deactivateRoute()
    }
  }

  private func deactivateAndDropSlots(_ keys: [GatewayEntryKey]) async {
    for key in keys {
      cancelMountTasks(for: key)
      cancelWatchTasks(for: key)
      slotTasks.removeValue(forKey: key)
      if let slot = slots.removeValue(forKey: key) {
        await slot.store.deactivateRoute()
      }
      if currentKey == key {
        currentKey = nil
      }
    }
  }

  private func syncWatches(for key: GatewayEntryKey) {
    guard let slot = slots[key] else { return }
    let store = slot.store
    var tasks = slotTasks[key] ?? SlotTasks()
    if store.connected {
      if tasks.watchRevision != store.connectionRevision || tasks.inboxWatchTask == nil {
        tasks.inboxWatchTask?.cancel()
        tasks.reviewsWatchTask?.cancel()
        tasks.watchRevision = store.connectionRevision
        tasks.inboxWatchTask = Task { @MainActor in
          await store.watchInbox()
        }
        tasks.reviewsWatchTask = Task { @MainActor in
          await store.watchReviews()
        }
        slotTasks[key] = tasks
      }
    } else if tasks.inboxWatchTask != nil || tasks.reviewsWatchTask != nil
      || tasks.watchRevision != store.connectionRevision
    {
      tasks.inboxWatchTask?.cancel()
      tasks.reviewsWatchTask?.cancel()
      tasks.inboxWatchTask = nil
      tasks.reviewsWatchTask = nil
      tasks.watchRevision = store.connectionRevision
      slotTasks[key] = tasks
    }
    syncTaskWatch(for: key)
  }

  private func syncTaskWatch(for key: GatewayEntryKey) {
    guard let slot = slots[key] else { return }
    let store = slot.store
    let tasksVM = slot.tasks
    let scope = store.deliveryScopeRevision
    var state = slotTasks[key] ?? SlotTasks()

    if store.connected {
      if tasksVisible && foreground {
        if state.tasksWatchTask == nil || state.tasksWatchRevision != store.connectionRevision
          || state.tasksWatchScope != scope
        {
          state.tasksWatchTask?.cancel()
          state.tasksAbilitiesTask?.cancel()
          state.tasksAbilitiesTask = nil
          state.tasksWatchRevision = store.connectionRevision
          state.tasksWatchScope = scope
          state.tasksAbilitiesRevision = store.connectionRevision
          state.tasksWatchTask = Task { @MainActor in
            await tasksVM.follow(scope: scope, connected: true)
          }
          slotTasks[key] = state
        }
      } else {
        if state.tasksWatchTask != nil {
          state.tasksWatchTask?.cancel()
          state.tasksWatchTask = nil
          state.tasksWatchRevision = -1
          state.tasksWatchScope = -1
        }
        if foreground && (state.tasksAbilitiesRevision != store.connectionRevision
          || state.tasksWatchScope != scope)
        {
          state.tasksAbilitiesTask?.cancel()
          state.tasksAbilitiesRevision = store.connectionRevision
          state.tasksWatchScope = scope
          state.tasksAbilitiesTask = Task { @MainActor in
            await tasksVM.refreshAbilities(scope: scope, connected: true)
          }
        }
        slotTasks[key] = state
      }
    } else {
      state.tasksWatchTask?.cancel()
      state.tasksAbilitiesTask?.cancel()
      state.tasksWatchTask = nil
      state.tasksAbilitiesTask = nil
      state.tasksWatchRevision = -1
      state.tasksAbilitiesRevision = -1
      state.tasksWatchScope = scope
      slotTasks[key] = state
      tasksVM.markDisconnected(scope: scope)
    }
  }

  private func syncAllTaskWatches() {
    for key in Array(slots.keys) {
      syncTaskWatch(for: key)
    }
    syncFallbackTaskWatch()
  }

  private func syncFallbackWatches() {
    let store = fallbackStore
    if currentKey == nil && store.connected {
      if fallbackWatchRevision != store.connectionRevision || fallbackInboxWatchTask == nil {
        fallbackInboxWatchTask?.cancel()
        fallbackReviewsWatchTask?.cancel()
        fallbackWatchRevision = store.connectionRevision
        fallbackInboxWatchTask = Task { @MainActor in
          await store.watchInbox()
        }
        fallbackReviewsWatchTask = Task { @MainActor in
          await store.watchReviews()
        }
      }
    } else {
      cancelFallbackWatches()
      fallbackWatchRevision = store.connectionRevision
    }
    syncFallbackTaskWatch()
  }

  private func syncFallbackTaskWatch() {
    let store = fallbackStore
    let tasksVM = fallbackTasks
    let scope = store.deliveryScopeRevision
    if currentKey == nil && store.connected {
      if tasksVisible && foreground {
        if fallbackTasksWatchTask == nil || fallbackTasksWatchRevision != store.connectionRevision
          || fallbackTasksWatchScope != scope
        {
          fallbackTasksWatchTask?.cancel()
          fallbackTasksAbilitiesTask?.cancel()
          fallbackTasksAbilitiesTask = nil
          fallbackTasksWatchRevision = store.connectionRevision
          fallbackTasksWatchScope = scope
          fallbackTasksAbilitiesRevision = store.connectionRevision
          fallbackTasksWatchTask = Task { @MainActor in
            await tasksVM.follow(scope: scope, connected: true)
          }
        }
      } else {
        if fallbackTasksWatchTask != nil {
          fallbackTasksWatchTask?.cancel()
          fallbackTasksWatchTask = nil
          fallbackTasksWatchRevision = -1
          fallbackTasksWatchScope = -1
        }
        if foreground && (fallbackTasksAbilitiesRevision != store.connectionRevision
          || fallbackTasksWatchScope != scope)
        {
          fallbackTasksAbilitiesTask?.cancel()
          fallbackTasksAbilitiesRevision = store.connectionRevision
          fallbackTasksWatchScope = scope
          fallbackTasksAbilitiesTask = Task { @MainActor in
            await tasksVM.refreshAbilities(scope: scope, connected: true)
          }
        }
      }
    } else {
      fallbackTasksWatchTask?.cancel()
      fallbackTasksAbilitiesTask?.cancel()
      fallbackTasksWatchTask = nil
      fallbackTasksAbilitiesTask = nil
      fallbackTasksWatchRevision = -1
      fallbackTasksAbilitiesRevision = -1
      fallbackTasksWatchScope = scope
      tasksVM.markDisconnected(scope: scope)
    }
  }

  private func cancelWatchTasks(for key: GatewayEntryKey) {
    slotTasks[key]?.inboxWatchTask?.cancel()
    slotTasks[key]?.reviewsWatchTask?.cancel()
    slotTasks[key]?.tasksWatchTask?.cancel()
    slotTasks[key]?.tasksAbilitiesTask?.cancel()
    slotTasks[key]?.inboxWatchTask = nil
    slotTasks[key]?.reviewsWatchTask = nil
    slotTasks[key]?.tasksWatchTask = nil
    slotTasks[key]?.tasksAbilitiesTask = nil
    slotTasks[key]?.tasksWatchRevision = -1
    slotTasks[key]?.tasksAbilitiesRevision = -1
  }

  private func cancelFallbackWatches() {
    fallbackInboxWatchTask?.cancel()
    fallbackReviewsWatchTask?.cancel()
    fallbackTasksWatchTask?.cancel()
    fallbackTasksAbilitiesTask?.cancel()
    fallbackInboxWatchTask = nil
    fallbackReviewsWatchTask = nil
    fallbackTasksWatchTask = nil
    fallbackTasksAbilitiesTask = nil
    fallbackTasksWatchRevision = -1
    fallbackTasksAbilitiesRevision = -1
  }

  private func cancelMountTasks(for key: GatewayEntryKey) {
    slotTasks[key]?.mountTask?.cancel()
    slotTasks[key]?.timeoutTask?.cancel()
    slotTasks[key]?.mountTask = nil
    slotTasks[key]?.timeoutTask = nil
  }

  private func syncCurrentStatus(for key: GatewayEntryKey, store: MessagesViewModel) async {
    let gatewayID = store.connectedGatewayID.flatMap(GatewayID.init(rawValue:))
    let status: GatewayConnectionState
    var detail: String? = nil
    if store.connected {
      status = .connected
    } else if store.accessRevoked {
      status = .refused
      detail = "Access refused"
    } else if store.reconnecting {
      status = .reconnecting
    } else if store.busy {
      status = .connecting
    } else if let failure = store.lastLinkFailure {
      switch failure {
      case .away:
        status = .asleep
        detail = "Asleep"
      case .denied, .introductionRefused:
        status = .refused
        detail = "Access refused"
      case .other(let text):
        status = .unreachable
        detail = text
      default:
        status = .unreachable
      }
    } else {
      status = .idle
    }
    await registry.syncCurrentStatus(status, gatewayID: gatewayID, detail: detail, for: key)
  }

  private func wayIn(for source: GatewaySource) -> WayIn {
    switch source {
    case .accountMac(let desktop):
      return .desktop(desktop)
    case .organization(let organization):
      return .organization(organization)
    case .address:
      return .saved
    }
  }

  private func applySnapshots(_ updated: [GatewaySnapshot]) {
    snapshots = updated
    let validKeys = Set(updated.map(\.key))
    for snapshot in updated {
      slots[snapshot.key]?.snapshot = snapshot
    }
    for key in Array(slots.keys) where !validKeys.contains(key) {
      cancelMountTasks(for: key)
      cancelWatchTasks(for: key)
      slotTasks.removeValue(forKey: key)
      if let dropped = slots.removeValue(forKey: key) {
        Task { await dropped.store.deactivateRoute() }
      }
    }
    if let currentKey, !validKeys.contains(currentKey) {
      self.currentKey = nil
    }
  }
}
