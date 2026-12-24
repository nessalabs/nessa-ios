import Foundation

/// What the connection policy asks one gateway entry to do right now.
public enum GatewayDemand: Equatable, Hashable, Sendable {
  /// Maintain a live product session.
  case live
  /// Stay closed and probe reachability after the given delay.
  case probe(after: Duration)
  /// Stay closed without probing.
  case idle
}

/// Current network and power constraints observed by the device.
public struct NetworkCost: Equatable, Hashable, Sendable {
  public let isExpensive: Bool
  public let isConstrained: Bool
  public let isLowPowerMode: Bool

  public var isRestricted: Bool {
    isExpensive || isConstrained || isLowPowerMode
  }

  public static let unconstrained = NetworkCost()

  public init(
    isExpensive: Bool = false,
    isConstrained: Bool = false,
    isLowPowerMode: Bool = false
  ) {
    self.isExpensive = isExpensive
    self.isConstrained = isConstrained
    self.isLowPowerMode = isLowPowerMode
  }
}

/// Input snapshot describing one gateway entry for `GatewayConnectionPolicy.decide`.
public struct GatewayPolicyEntry: Equatable, Sendable {
  public let key: GatewayEntryKey
  public let gatewayID: GatewayID?
  public let status: GatewayConnectionState
  /// When the account directory last heard from this Mac (server/relay epoch ms), if known.
  ///
  /// Must use the same server/relay clock as `asleepSinceMs` and `nowMs` so directory
  /// freshness and wake-after-asleep comparisons are not skewed by device wall-clock drift.
  public let directoryUpdatedAtMs: UInt64?
  /// When this entry entered `.asleep` (e.g. from a relay `.away` event), in server/relay
  /// epoch ms, if known.
  ///
  /// Must use the same server/relay clock as `directoryUpdatedAtMs` and `nowMs`.
  public let asleepSinceMs: UInt64?
  /// Consecutive away/probe backoff step.
  public let probeBackoff: Int
  /// Whether a scheduled probe timer has fired for this entry and it is awaiting a dial slot.
  public let isProbeDue: Bool
  /// Whether this entry has pending outbox sends that require a live connection.
  public let hasPendingSends: Bool
  /// Whether this entry has already refreshed its list once while unfocused on a restricted network.
  public let hasRefreshedOnce: Bool
  /// When this entry became unfocused (epoch ms), for idle eviction on restricted networks.
  public let unfocusedSinceMs: UInt64?

  public init(
    key: GatewayEntryKey,
    gatewayID: GatewayID? = nil,
    status: GatewayConnectionState = .idle,
    directoryUpdatedAtMs: UInt64? = nil,
    asleepSinceMs: UInt64? = nil,
    probeBackoff: Int = 0,
    isProbeDue: Bool = false,
    hasPendingSends: Bool = false,
    hasRefreshedOnce: Bool = false,
    unfocusedSinceMs: UInt64? = nil
  ) {
    self.key = key
    self.gatewayID = gatewayID
    self.status = status
    self.directoryUpdatedAtMs = directoryUpdatedAtMs
    self.asleepSinceMs = asleepSinceMs
    self.probeBackoff = probeBackoff
    self.isProbeDue = isProbeDue
    self.hasPendingSends = hasPendingSends
    self.hasRefreshedOnce = hasRefreshedOnce
    self.unfocusedSinceMs = unfocusedSinceMs
  }
}

/// Pure connection policy deciding which entries should be live, probing, or idle.
public enum GatewayConnectionPolicy {
  /// How old a sighting may be and still count as fresh. Nessa Cloud keeps only the hour in
  /// which a computer was last used, so a sighting of a moment ago can read as an hour old.
  public static let awakeWindowMs: UInt64 = sightingPrecisionMs + 5 * 60 * 1_000
  /// Nessa Cloud rounds the time of a sighting down to this.
  public static let sightingPrecisionMs: UInt64 = 60 * 60 * 1_000
  /// Unfocused idle eviction window on restricted networks (10 minutes).
  public static let idleEvictionWindowMs: UInt64 = 10 * 60 * 1_000
  /// Maximum number of entries allowed to dial concurrently during launch/reconnect.
  public static let maxConcurrentConnecting = 2

  /// Decides the demand for every entry given app foreground state, network/power cost,
  /// currently focused gateways (filter target, open chat/task), and current time.
  ///
  /// `nowMs`, `GatewayPolicyEntry.directoryUpdatedAtMs`, and `GatewayPolicyEntry.asleepSinceMs`
  /// must all be on the same server/relay clock (epoch ms).
  public static func decide(
    entries: [GatewayPolicyEntry],
    foreground: Bool,
    cost: NetworkCost,
    focus: Set<GatewayID>,
    nowMs: UInt64,
    filterTarget: GatewayID? = nil,
    lastUsed: GatewayID? = nil
  ) -> [GatewayEntryKey: GatewayDemand] {
    guard foreground else {
      return Dictionary(uniqueKeysWithValues: entries.map { ($0.key, .idle) })
    }

    var demands: [GatewayEntryKey: GatewayDemand] = [:]
    var candidatesToConnect: [GatewayPolicyEntry] = []
    var inFlightConnectingCount = 0

    for entry in entries {
      if entry.status == .refused || entry.status == .identityChanged {
        demands[entry.key] = .idle
        continue
      }

      let isFocused =
        entry.hasPendingSends || (entry.gatewayID.map { focus.contains($0) } ?? false)
      let directoryStale = isDirectoryStale(entry.directoryUpdatedAtMs, nowMs: nowMs)
      let wokeByDirectory = isDirectoryNewerThanAsleep(
        directoryUpdatedAtMs: entry.directoryUpdatedAtMs,
        asleepSinceMs: entry.asleepSinceMs,
        nowMs: nowMs
      )
      let idleNeedsBackoff =
        entry.status == .idle
        && (directoryStale
          || ((entry.asleepSinceMs != nil || entry.probeBackoff > 0) && !wokeByDirectory))
      let waitingForProbe =
        // An asleep entry dials only when its probe is due; a fresher directory wakes it
        // through `GatewayEntryEvent.directorySighting`, which moves it to idle first.
        (entry.status == .asleep && !entry.isProbeDue)
        || (entry.status == .unreachable && !entry.isProbeDue)
        || idleNeedsBackoff

      if cost.isRestricted {
        if isFocused {
          if isInFlightConnect(entry.status) {
            // Never demote an already in-flight dial (e.g. probe or explicit reconnect),
            // even when the directory sighting is stale; count it against the cap.
            demands[entry.key] = .live
            inFlightConnectingCount += 1
          } else if entry.status == .connected {
            demands[entry.key] = .live
          } else if waitingForProbe {
            demands[entry.key] = .probe(
              after: GatewayEntryMachine.probeDelay(for: entry.probeBackoff)
            )
          } else {
            candidatesToConnect.append(entry)
          }
        } else {
          // Unfocused on a restricted network: refresh once, then idle; or evict after 10 min.
          if entry.status == .connected {
            if shouldEvictUnfocused(entry, nowMs: nowMs) {
              demands[entry.key] = .idle
            } else {
              demands[entry.key] = .live
            }
          } else if !entry.hasRefreshedOnce {
            if isInFlightConnect(entry.status) {
              demands[entry.key] = .live
              inFlightConnectingCount += 1
            } else if waitingForProbe
              || entry.status == .unreachable
              || (entry.status == .asleep && !entry.isProbeDue)
            {
              demands[entry.key] = .idle
            } else {
              candidatesToConnect.append(entry)
            }
          } else {
            demands[entry.key] = .idle
          }
        }
      } else {
        // Foreground, unconstrained network.
        if isInFlightConnect(entry.status) {
          // Never demote an already in-flight dial (e.g. probe or explicit reconnect),
          // even when the directory sighting is stale; count it against the cap.
          demands[entry.key] = .live
          inFlightConnectingCount += 1
        } else if entry.status == .connected {
          demands[entry.key] = .live
        } else if waitingForProbe {
          demands[entry.key] = .probe(
            after: GatewayEntryMachine.probeDelay(for: entry.probeBackoff)
          )
        } else {
          candidatesToConnect.append(entry)
        }
      }
    }

    // Launch order: fill remaining connect slots (up to maxConcurrentConnecting total
    // including already in-flight dials) in priority order:
    // 1. filter's Mac, 2. last-used Mac, 3. directory fresh, 4. the rest.
    let orderedCandidates = candidatesToConnect.sorted { lhs, rhs in
      let leftRank = launchPriority(
        lhs, filterTarget: filterTarget, lastUsed: lastUsed, nowMs: nowMs
      )
      let rightRank = launchPriority(
        rhs, filterTarget: filterTarget, lastUsed: lastUsed, nowMs: nowMs
      )
      if leftRank != rightRank {
        return leftRank < rightRank
      }
      return lhs.key.rawValue.uuidString < rhs.key.rawValue.uuidString
    }

    let remainingSlots = max(0, maxConcurrentConnecting - inFlightConnectingCount)
    for (index, candidate) in orderedCandidates.enumerated() {
      if index < remainingSlots {
        demands[candidate.key] = .live
      } else if candidate.status == .asleep || candidate.status == .unreachable {
        // Over dial cap: keep asleep/unreachable entries in their current phase
        // with their probe deferred rather than demoting them to .idle.
        demands[candidate.key] = .probe(
          after: GatewayEntryMachine.probeDelay(for: candidate.probeBackoff)
        )
      } else {
        demands[candidate.key] = .idle
      }
    }

    return demands
  }

  private static func isInFlightConnect(_ status: GatewayConnectionState) -> Bool {
    switch status {
    case .connecting, .identifying, .reconnecting:
      return true
    case .idle, .connected, .asleep, .unreachable, .refused, .identityChanged:
      return false
    }
  }

  private static func isDirectoryFresh(_ updatedAtMs: UInt64?, nowMs: UInt64) -> Bool {
    guard let updatedAtMs, updatedAtMs > 0, nowMs >= updatedAtMs else { return false }
    return nowMs - updatedAtMs <= awakeWindowMs
  }

  private static func isDirectoryNewerThanAsleep(
    directoryUpdatedAtMs: UInt64?,
    asleepSinceMs: UInt64?,
    nowMs: UInt64
  ) -> Bool {
    guard isDirectoryFresh(directoryUpdatedAtMs, nowMs: nowMs),
      let directoryUpdatedAtMs,
      let asleepSinceMs
    else { return false }
    return directoryUpdatedAtMs > asleepSinceMs
  }

  private static func isDirectoryStale(_ updatedAtMs: UInt64?, nowMs: UInt64) -> Bool {
    guard let updatedAtMs, updatedAtMs > 0, nowMs >= updatedAtMs else { return false }
    return nowMs - updatedAtMs > awakeWindowMs
  }

  private static func shouldEvictUnfocused(
    _ entry: GatewayPolicyEntry,
    nowMs: UInt64
  ) -> Bool {
    if !entry.hasRefreshedOnce {
      return false
    }
    guard let since = entry.unfocusedSinceMs else {
      return true
    }
    return nowMs >= since && nowMs - since >= idleEvictionWindowMs
  }

  private static func launchPriority(
    _ entry: GatewayPolicyEntry,
    filterTarget: GatewayID?,
    lastUsed: GatewayID?,
    nowMs: UInt64
  ) -> Int {
    if let filterTarget, entry.gatewayID == filterTarget {
      return 0
    }
    if let lastUsed, entry.gatewayID == lastUsed {
      return 1
    }
    if isDirectoryFresh(entry.directoryUpdatedAtMs, nowMs: nowMs) {
      return 2
    }
    return 3
  }
}
