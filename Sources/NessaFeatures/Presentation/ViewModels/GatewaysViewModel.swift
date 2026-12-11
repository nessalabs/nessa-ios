import Foundation
import Observation

/// Aggregate presentation owner holding one `MessagesViewModel` (and matching
/// `TasksViewModel`) per registered gateway, backed by `GatewayRegistry`.
///
/// For slice 4, `GatewaysViewModel` and `GatewayRegistry` only decide which
/// store is current (matching `WayIn` precedence + slice 3's current Mac) and
/// own per-gateway store instances. The current store retains its own
/// `ConnectionRecovery`, `resumeConnection`/`suspendConnection` on scene phase,
/// automatic-connection preference, Disconnect/Connect semantics, and
/// `reconnectLinked`.
@Observable
@MainActor
public final class GatewaysViewModel {
  struct Slot {
    var snapshot: GatewaySnapshot
    var source: GatewaySource
    let store: MessagesViewModel
    let tasks: TasksViewModel
  }

  private let registry: GatewayRegistry
  @ObservationIgnored private let linkedProducts: (any LinkedProductOpening)?
  @ObservationIgnored private let hostedProducts: (any HostedProductOpening)?
  @ObservationIgnored private let storeFactory:
    @MainActor (
      GatewaySource,
      (@Sendable (String) async -> Bool)?,
      (@Sendable () async -> Void)?
    ) -> MessagesViewModel
  @ObservationIgnored private let tasksFactory: @MainActor (MessagesViewModel) -> TasksViewModel
  @ObservationIgnored private var wired = false
  @ObservationIgnored private var snapshotObserverTask: Task<Void, Never>?
  @ObservationIgnored private var coordinationOps: Task<Void, Never>?
  @ObservationIgnored private var instance = ""
  @ObservationIgnored private var fixedCredential = ""
  @ObservationIgnored private var foreground = true

  private var slots: [GatewayEntryKey: Slot] = [:]
  private let fallbackStore: MessagesViewModel
  private let fallbackTasks: TasksViewModel
  public private(set) var currentKey: GatewayEntryKey?
  public private(set) var snapshots: [GatewaySnapshot] = []

  init(
    registry: GatewayRegistry,
    linkedProducts: (any LinkedProductOpening)? = nil,
    hostedProducts: (any HostedProductOpening)? = nil,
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
    self.storeFactory = storeFactory
    self.tasksFactory = resolvedTasksFactory
    let fallback = storeFactory(.address(""), nil, nil)
    self.fallbackStore = fallback
    self.fallbackTasks = resolvedTasksFactory(fallback)
  }

  deinit {
    snapshotObserverTask?.cancel()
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
  /// `connectionRevision` changes, so inbox/review/task watches restart
  /// identically to `.task(id: store.connectionRevision)`.
  public var activeConnectionToken: String {
    "\(activeScopeToken):\(current.connectionRevision)"
  }

  /// Looks up a per-gateway store by its registry entry key.
  public func store(for key: GatewayEntryKey) -> MessagesViewModel? {
    slots[key]?.store
  }

  /// Looks up a per-gateway store by its learned `GatewayID`.
  public func store(for gatewayID: GatewayID) -> MessagesViewModel? {
    slots.values.first { $0.snapshot.gatewayID == gatewayID }?.store
  }

  /// Looks up a per-gateway tasks view model by its registry entry key.
  public func tasks(for key: GatewayEntryKey) -> TasksViewModel? {
    slots[key]?.tasks
  }

  /// Ensures `GatewayRegistry`'s snapshot stream is observed.
  private func ensureWired() async {
    guard !wired else { return }
    wired = true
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

  /// Synchronizes the registry with the approved Macs and organization, closes
  /// any non-current store, and enters the current store using `MessagesViewModel.enter`.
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
      await self.deactivateNonCurrentStores(except: targetKey)
      self.currentKey = targetKey

      if let targetKey, let entry = await self.registry.entry(for: targetKey) {
        let slot = self.ensureSlot(for: targetKey, entry: entry)
        slot.store.reloadAutomaticConnectionPreference()
        // In the background the store is suspended first, so `enter` only
        // records its way in and the next foreground resumes it.
        if self.foreground {
          slot.store.markForeground()
        } else {
          await slot.store.suspendConnection()
        }
        let way = self.wayIn(for: entry.source)
        let explicit = asked || made?.names(way) == true
        await slot.store.enter(
          way,
          address: savedAddress,
          instance: instance,
          hosted: self.hostedProducts,
          linked: self.linkedProducts,
          explicit: explicit
        )
        if self.foreground { entered = (targetKey, slot.store) }
      } else {
        self.fallbackStore.reloadAutomaticConnectionPreference()
        if self.foreground {
          self.fallbackStore.markForeground()
        } else {
          await self.fallbackStore.suspendConnection()
        }
        let explicit = asked || made?.names(.saved) == true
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
      }
      self.applySnapshots(await self.registry.currentSnapshots())
    }

    if let (key, store) = entered {
      await store.settled()
      if let key, currentKey == key {
        await syncConnectedStatus(for: key, store: store)
      }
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
      await self.deactivateNonCurrentStores(except: targetKey)
      self.currentKey = targetKey

      if let targetKey, let entry = await self.registry.entry(for: targetKey) {
        let slot = self.ensureSlot(for: targetKey, entry: entry)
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
        await syncConnectedStatus(for: key, store: store)
      }
      applySnapshots(await registry.currentSnapshots())
    }
  }

  /// Explicitly selects a registered gateway entry to be the current entry.
  public func select(_ key: GatewayEntryKey) async {
    var entered: (key: GatewayEntryKey, store: MessagesViewModel)?
    await serially {
      await self.ensureWired()
      await self.registry.select(key)
      let targetKey = await self.registry.activeKey()
      await self.deactivateNonCurrentStores(except: targetKey)
      self.currentKey = targetKey

      if let targetKey, let entry = await self.registry.entry(for: targetKey) {
        let slot = self.ensureSlot(for: targetKey, entry: entry)
        slot.store.reloadAutomaticConnectionPreference()
        if self.foreground {
          slot.store.markForeground()
          switch entry.source {
          case .accountMac, .organization:
            let way = self.wayIn(for: entry.source)
            await slot.store.enter(
              way,
              address: "",
              instance: self.instance,
              hosted: self.hostedProducts,
              linked: self.linkedProducts,
              explicit: true
            )
          case .address(let address):
            await slot.store.connect(
              address: address, credential: self.fixedCredential, instance: self.instance,
              automatically: false)
          }
          entered = (targetKey, slot.store)
        } else {
          await slot.store.suspendConnection()
        }
      }
      self.applySnapshots(await self.registry.currentSnapshots())
    }

    if let (key, store) = entered {
      await store.settled()
      if currentKey == key {
        await syncConnectedStatus(for: key, store: store)
      }
      applySnapshots(await registry.currentSnapshots())
    }
  }

  /// Updates app foreground state: backgrounding suspends all stores;
  /// foregrounding resumes the current store via `resumeConnection()` without
  /// clearing its conversations, views, pins, or pending commands.
  public func setForeground(_ active: Bool) async {
    await serially {
      await self.ensureWired()
      guard self.foreground != active else { return }
      self.foreground = active
      await self.registry.setForeground(active)
      if active {
        self.current.reloadAutomaticConnectionPreference()
        self.current.resumeConnection()
      } else {
        for (key, slot) in self.slots {
          await slot.store.suspendConnection()
          await self.registry.markInactive(key)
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
        await syncConnectedStatus(for: key, store: slot.store)
      }
    } else {
      await fallbackStore.reconnectSavedConnection()
    }
    applySnapshots(await registry.currentSnapshots())
  }

  /// Ensures a store slot exists for a registered key (used by tests exercising
  /// concurrent or duplicate handshakes against a non-current entry).
  func ensureStore(for key: GatewayEntryKey) async -> MessagesViewModel? {
    guard let entry = await registry.entry(for: key) else { return nil }
    return ensureSlot(for: key, entry: entry).store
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
      {
        await registry.markInactive(key)
      }
    )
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

  private func deactivateAndDropSlots(_ keys: [GatewayEntryKey]) async {
    for key in keys {
      if let slot = slots.removeValue(forKey: key) {
        await slot.store.deactivateRoute()
      }
      if currentKey == key {
        currentKey = nil
      }
    }
  }

  private func deactivateNonCurrentStores(except targetKey: GatewayEntryKey?) async {
    if let previousKey = currentKey, previousKey != targetKey, let oldSlot = slots[previousKey] {
      await oldSlot.store.deactivateRoute()
      await registry.markInactive(previousKey)
    } else if currentKey == nil, targetKey != nil {
      await fallbackStore.deactivateRoute()
    }

    for (key, slot) in slots where key != targetKey {
      if slot.store.connected || slot.store.busy || slot.store.reconnecting {
        await slot.store.deactivateRoute()
        await registry.markInactive(key)
      }
    }

    if targetKey != nil,
      fallbackStore.connected || fallbackStore.busy || fallbackStore.reconnecting
    {
      await fallbackStore.deactivateRoute()
    }
  }

  private func syncConnectedStatus(for key: GatewayEntryKey, store: MessagesViewModel) async {
    if store.connected {
      let gatewayID = store.connectedGatewayID.flatMap(GatewayID.init(rawValue:))
      await registry.markConnected(key, gatewayID: gatewayID)
    } else if !store.busy {
      await registry.markInactive(key)
    }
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
      if let dropped = slots.removeValue(forKey: key) {
        Task { await dropped.store.deactivateRoute() }
      }
    }
    if let currentKey, !validKeys.contains(currentKey) {
      self.currentKey = nil
    }
  }
}
