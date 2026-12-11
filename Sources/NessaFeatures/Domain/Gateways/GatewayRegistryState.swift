import Foundation

/// Outcome of admitting a gateway entry after its handshake reports a `GatewayID`.
public enum GatewayAdmission: Equatable, Sendable {
  /// The entry is admitted under the reported `GatewayID`.
  case admitted
  /// One or more other entries already own the reported `GatewayID`. Keep `keep` and
  /// retire every entry in `retire` (sorted deterministically by key UUID string).
  case duplicate(keep: GatewayEntryKey, retire: [GatewayEntryKey])
  /// The same pinned entry previously bound `from` and now reports a new `GatewayID`.
  case rekeyed(from: GatewayID)
  /// The entry key is not registered (for example, already retired or forgotten before
  /// its handshake completed).
  case refused
}

/// One entry tracked by `GatewayRegistryState`.
public struct GatewayRegistryEntry: Equatable, Sendable {
  public let key: GatewayEntryKey
  public var source: GatewaySource
  public var gatewayID: GatewayID?
  public var status: GatewayConnectionState
  public var linkedAtMs: UInt64

  public init(
    key: GatewayEntryKey,
    source: GatewaySource,
    gatewayID: GatewayID? = nil,
    status: GatewayConnectionState = .idle,
    linkedAtMs: UInt64? = nil
  ) {
    self.key = key
    self.source = source
    self.gatewayID = gatewayID
    self.status = status
    self.linkedAtMs = linkedAtMs ?? source.linkedAtMs
  }
}

/// Pure registry state holding gateway entries and deduplication rules.
///
/// Invariant: at most one entry per `GatewayID` may be in an active session state
/// (`{.connecting, .identifying, .connected, .reconnecting}`).
public struct GatewayRegistryState: Equatable, Sendable {
  public private(set) var entries: [GatewayEntryKey: GatewayRegistryEntry]

  public static let activeStates: Set<GatewayConnectionState> = Set(
    GatewayConnectionState.allCases.filter(\.isActiveSession)
  )

  public init(entries: [GatewayRegistryEntry] = []) {
    var map: [GatewayEntryKey: GatewayRegistryEntry] = [:]
    for entry in entries {
      map[entry.key] = entry
    }
    self.entries = map
  }

  /// Registers or updates an entry by its key.
  ///
  /// For `.address` entries, if an entry with the same address already exists under
  /// another key, that entry is updated in place rather than creating a duplicate.
  @discardableResult
  public mutating func upsert(_ entry: GatewayRegistryEntry) -> GatewayEntryKey {
    if case .address(let address) = entry.source,
      let existing = entries.values.first(where: { existing in
        if case .address(let existingAddress) = existing.source {
          return existingAddress == address
        }
        return false
      }),
      existing.key != entry.key
    {
      var updated = existing
      updated.source = entry.source
      if let gatewayID = entry.gatewayID {
        updated.gatewayID = gatewayID
      }
      updated.status = entry.status
      updated.linkedAtMs = entry.linkedAtMs
      entries[existing.key] = updated
      return existing.key
    }

    entries[entry.key] = entry
    return entry.key
  }

  /// Upserts a dev/launch `.address` entry without creating duplicates for the same address.
  @discardableResult
  public mutating func upsertAddress(
    _ address: String,
    key: GatewayEntryKey = GatewayEntryKey()
  ) -> GatewayEntryKey {
    upsert(GatewayRegistryEntry(key: key, source: .address(address)))
  }

  /// Removes an entry from the registry.
  @discardableResult
  public mutating func remove(_ key: GatewayEntryKey) -> GatewayRegistryEntry? {
    entries.removeValue(forKey: key)
  }

  /// Updates an entry's connection status.
  public mutating func updateStatus(
    _ status: GatewayConnectionState,
    for key: GatewayEntryKey
  ) {
    entries[key]?.status = status
  }

  /// Whether `key` is allowed to start a live mount without violating the
  /// unique-active-gateway invariant for a known `GatewayID`.
  public func canMount(_ key: GatewayEntryKey) -> Bool {
    guard let entry = entries[key] else { return false }
    guard let gatewayID = entry.gatewayID else { return true }
    return !entries.values.contains { other in
      other.key != key
        && other.gatewayID == gatewayID
        && other.status.isActiveSession
    }
  }

  /// Admits `key` after its handshake reports `reported`.
  ///
  /// - If `key` is not registered (e.g. already retired or forgotten), returns `.refused`.
  /// - If one or more other entries already own `reported`, resolves the collision
  ///   deterministically by preferring `.connected`, then `.reconnecting`, then the newest
  ///   `linkedAtMs`, then the lexicographically smallest key UUID string, and retires all
  ///   losers from the registry in one call.
  /// - If `key` previously bound a different `GatewayID` and no other entry owns
  ///   `reported`, re-binds `key` to `reported` and returns `.rekeyed(from:)`.
  /// - Otherwise binds `key` to `reported` and returns `.admitted`.
  public mutating func admit(
    _ key: GatewayEntryKey,
    reported: GatewayID
  ) -> GatewayAdmission {
    guard var incoming = entries[key] else {
      return .refused
    }

    let others = entries.values.filter { $0.key != key && $0.gatewayID == reported }
    if !others.isEmpty {
      let claimants = others + [incoming]
      guard let winner = claimants.min(by: Self.isPreferred) else {
        return .refused
      }
      let losers = claimants
        .filter { $0.key != winner.key }
        .map(\.key)
        .sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }

      for loser in losers {
        entries.removeValue(forKey: loser)
      }
      if var kept = entries[winner.key] {
        kept.gatewayID = reported
        entries[winner.key] = kept
      }
      return .duplicate(keep: winner.key, retire: losers)
    }

    if let previous = incoming.gatewayID, previous != reported {
      incoming.gatewayID = reported
      entries[key] = incoming
      return .rekeyed(from: previous)
    }

    incoming.gatewayID = reported
    entries[key] = incoming
    return .admitted
  }

  /// All entries currently claiming `gatewayID` in an active session state.
  public func activeEntries(for gatewayID: GatewayID) -> [GatewayRegistryEntry] {
    entries.values.filter {
      $0.gatewayID == gatewayID && $0.status.isActiveSession
    }
  }

  /// True iff every `GatewayID` has at most one entry in an active session state
  /// (`{.connecting, .identifying, .connected, .reconnecting}`).
  public var satisfiesUniqueActiveGatewayInvariant: Bool {
    var seen: Set<GatewayID> = []
    for entry in entries.values {
      guard let gatewayID = entry.gatewayID, entry.status.isActiveSession else {
        continue
      }
      if !seen.insert(gatewayID).inserted {
        return false
      }
    }
    return true
  }

  private static func protectionTier(_ status: GatewayConnectionState) -> Int {
    switch status {
    case .connected:
      return 2
    case .reconnecting:
      return 1
    case .idle, .connecting, .identifying, .asleep, .unreachable, .refused, .identityChanged:
      return 0
    }
  }

  /// Strict total ordering for duplicate admission tie-breaking:
  /// 1. `.connected` > `.reconnecting` > other statuses
  /// 2. Newer `linkedAtMs`
  /// 3. Lexicographically smaller key UUID string
  private static func isPreferred(
    _ lhs: GatewayRegistryEntry,
    over rhs: GatewayRegistryEntry
  ) -> Bool {
    let leftTier = protectionTier(lhs.status)
    let rightTier = protectionTier(rhs.status)
    if leftTier != rightTier {
      return leftTier > rightTier
    }
    if lhs.linkedAtMs != rhs.linkedAtMs {
      return lhs.linkedAtMs > rhs.linkedAtMs
    }
    return lhs.key.rawValue.uuidString < rhs.key.rawValue.uuidString
  }
}
