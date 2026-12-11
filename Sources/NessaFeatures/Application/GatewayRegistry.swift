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

/// Port through which `GatewayRegistry` can mount and close per-gateway stores
/// when multi-live policy activates in later slices.
public protocol GatewayMounting: Sendable {
  func mount(key: GatewayEntryKey, version: Int) async
  func close(key: GatewayEntryKey) async
}

/// Owns the registered gateway records, active-session admission state, and
/// selection precedence.
///
/// For slice 4, `GatewayRegistry` decides which entry is current (fixed
/// `.address` > explicit selection > organization > current Mac, matching
/// `WayIn` precedence + slice 3's current Mac) and serializes handshake
/// admission. The current per-gateway store retains its own connection
/// lifecycle, recovery, and foreground/background handling.
public actor GatewayRegistry {
  private var state = GatewayRegistryState()
  private var lastConnectedAtMs: [GatewayEntryKey: UInt64] = [:]
  private var currentDesktopID: UUID?
  private var explicitSelectedKey: GatewayEntryKey?
  private var organizationKey: GatewayEntryKey?
  private var fixedAddressKey: GatewayEntryKey?
  private var foreground = true
  private var snapshotContinuations: [UUID: AsyncStream<[GatewaySnapshot]>.Continuation] = [:]

  public init() {}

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

  /// The single entry selected to be current under slice 4's policy, if any.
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

  /// Records the app's foreground state.
  public func setForeground(_ active: Bool) {
    guard foreground != active else { return }
    foreground = active
    publishSnapshots()
  }

  /// Marks `key` as connected and binds `gatewayID` only when genuinely known.
  public func markConnected(_ key: GatewayEntryKey, gatewayID: GatewayID? = nil) {
    guard var entry = state.entries[key] else { return }
    entry.status = .connected
    if let gatewayID {
      entry.gatewayID = gatewayID
    }
    state.upsert(entry)
    lastConnectedAtMs[key] = UInt64(Date().timeIntervalSince1970 * 1000)
    publishSnapshots()
  }

  /// Marks `key` as idle/inactive so it no longer counts as a live session claimant.
  public func markInactive(_ key: GatewayEntryKey) {
    guard state.entries[key] != nil else { return }
    state.updateStatus(.idle, for: key)
    publishSnapshots()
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
  /// duplicate never deletes or unlinks any approved Mac record.
  public func admit(_ key: GatewayEntryKey, reported: GatewayID) -> Bool {
    guard var incoming = state.entries[key] else { return false }
    let hasActiveClaimant = state.entries.values.contains { other in
      other.key != key
        && other.gatewayID == reported
        && other.status.isActiveSession
    }
    if hasActiveClaimant {
      return false
    }

    incoming.gatewayID = reported
    incoming.status = .connected
    state.upsert(incoming)
    lastConnectedAtMs[key] = UInt64(Date().timeIntervalSince1970 * 1000)
    publishSnapshots()
    return true
  }

  // MARK: - Helpers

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
    state.remove(key)
    lastConnectedAtMs.removeValue(forKey: key)
    if explicitSelectedKey == key { explicitSelectedKey = nil }
    if organizationKey == key { organizationKey = nil }
    if fixedAddressKey == key { fixedAddressKey = nil }
  }

  private func buildSnapshots() -> [GatewaySnapshot] {
    state.entries.values
      .map { entry in
        GatewaySnapshot(
          key: entry.key,
          gatewayID: entry.gatewayID,
          label: entry.source.defaultLabel,
          kind: entry.source.kind,
          status: entry.status,
          detail: nil,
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
