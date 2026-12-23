import Foundation
import Testing

@testable import NessaFeatures

@Suite struct GatewayConnectionPolicyTests {
  private static let nowMs: UInt64 = 100_000_000
  private static let gwA = GatewayID(rawValue: "gw-a")!
  private static let gwB = GatewayID(rawValue: "gw-b")!
  private static let gwC = GatewayID(rawValue: "gw-c")!
  private static let gwD = GatewayID(rawValue: "gw-d")!

  @Test func backgroundSuspendsEveryEntryToIdle() {
    let k1 = GatewayEntryKey()
    let k2 = GatewayEntryKey()
    let entries = [
      GatewayPolicyEntry(key: k1, gatewayID: Self.gwA, status: .connected, hasPendingSends: true),
      GatewayPolicyEntry(key: k2, gatewayID: Self.gwB, status: .asleep),
    ]

    let demands = GatewayConnectionPolicy.decide(
      entries: entries,
      foreground: false,
      cost: .unconstrained,
      focus: [Self.gwA],
      nowMs: Self.nowMs
    )

    #expect(demands == [k1: .idle, k2: .idle])
  }

  @Test func foregroundUnconstrainedKeepsAllConnectedLive() {
    let k1 = GatewayEntryKey()
    let k2 = GatewayEntryKey()
    let k3 = GatewayEntryKey()
    let entries = [
      GatewayPolicyEntry(key: k1, gatewayID: Self.gwA, status: .connected),
      GatewayPolicyEntry(key: k2, gatewayID: Self.gwB, status: .connected),
      GatewayPolicyEntry(key: k3, gatewayID: Self.gwC, status: .connected),
    ]

    let demands = GatewayConnectionPolicy.decide(
      entries: entries,
      foreground: true,
      cost: .unconstrained,
      focus: [],
      nowMs: Self.nowMs
    )

    #expect(demands == [k1: .live, k2: .live, k3: .live])
  }

  @Test func launchOrderConnectsAtMostTwoInPriorityOrder() {
    let restKey = GatewayEntryKey()
    let freshKey = GatewayEntryKey()
    let lastUsedKey = GatewayEntryKey()
    let filterKey = GatewayEntryKey()

    let entries = [
      GatewayPolicyEntry(key: restKey, gatewayID: Self.gwD, status: .idle),
      GatewayPolicyEntry(
        key: freshKey, gatewayID: Self.gwC, status: .idle,
        directoryUpdatedAtMs: Self.nowMs - 60_000),
      GatewayPolicyEntry(key: lastUsedKey, gatewayID: Self.gwB, status: .idle),
      GatewayPolicyEntry(key: filterKey, gatewayID: Self.gwA, status: .idle),
    ]

    // Top 2: filterTarget (gwA) and lastUsed (gwB).
    let firstWave = GatewayConnectionPolicy.decide(
      entries: entries,
      foreground: true,
      cost: .unconstrained,
      focus: [Self.gwA],
      nowMs: Self.nowMs,
      filterTarget: Self.gwA,
      lastUsed: Self.gwB
    )

    #expect(firstWave[filterKey] == .live)
    #expect(firstWave[lastUsedKey] == .live)
    #expect(firstWave[freshKey] == .idle)
    #expect(firstWave[restKey] == .idle)

    // Once filterTarget is connected, freshKey gets the next launch slot before restKey.
    let secondWaveEntries = [
      GatewayPolicyEntry(key: restKey, gatewayID: Self.gwD, status: .idle),
      GatewayPolicyEntry(
        key: freshKey, gatewayID: Self.gwC, status: .idle,
        directoryUpdatedAtMs: Self.nowMs - 60_000),
      GatewayPolicyEntry(key: lastUsedKey, gatewayID: Self.gwB, status: .connecting),
      GatewayPolicyEntry(key: filterKey, gatewayID: Self.gwA, status: .connected),
    ]

    let secondWave = GatewayConnectionPolicy.decide(
      entries: secondWaveEntries,
      foreground: true,
      cost: .unconstrained,
      focus: [Self.gwA],
      nowMs: Self.nowMs,
      filterTarget: Self.gwA,
      lastUsed: Self.gwB
    )

    #expect(secondWave[filterKey] == .live)
    #expect(secondWave[lastUsedKey] == .live)
    #expect(secondWave[freshKey] == .live)
    #expect(secondWave[restKey] == .idle)
  }

  @Test func asleepAndStaleDirectoryUseProbeBackoffAndWakeOnlyWhenDirectoryNewerThanAsleep() {
    let asleepKey = GatewayEntryKey()
    let staleKey = GatewayEntryKey()
    let staleSightingAsleepKey = GatewayEntryKey()
    let unknownAsleepTimeKey = GatewayEntryKey()
    let wokenKey = GatewayEntryKey()

    let entries = [
      GatewayPolicyEntry(key: asleepKey, gatewayID: Self.gwA, status: .asleep, probeBackoff: 1),
      GatewayPolicyEntry(
        key: staleKey, gatewayID: Self.gwB, status: .idle,
        directoryUpdatedAtMs: Self.nowMs - GatewayConnectionPolicy.awakeWindowMs - 1_000,
        probeBackoff: 0),
      // Directory sighting is fresh, but OLDER than when the Mac went asleep -> must NOT loop!
      GatewayPolicyEntry(
        key: staleSightingAsleepKey, gatewayID: Self.gwC, status: .asleep,
        directoryUpdatedAtMs: Self.nowMs - 10_000,
        asleepSinceMs: Self.nowMs - 5_000,
        probeBackoff: 1),
      // Directory sighting is fresh, but asleepSinceMs is unknown -> must NOT loop!
      GatewayPolicyEntry(
        key: unknownAsleepTimeKey, gatewayID: Self.gwD, status: .asleep,
        directoryUpdatedAtMs: Self.nowMs - 10_000,
        asleepSinceMs: nil,
        probeBackoff: 2),
      // Directory is fresh and newer than asleepSinceMs, but the policy alone does not wake it.
      GatewayPolicyEntry(
        key: wokenKey, status: .asleep,
        directoryUpdatedAtMs: Self.nowMs - 10_000,
        asleepSinceMs: Self.nowMs - 20_000,
        probeBackoff: 2),
    ]

    let demands = GatewayConnectionPolicy.decide(
      entries: entries,
      foreground: true,
      cost: .unconstrained,
      focus: [],
      nowMs: Self.nowMs
    )

    #expect(demands[asleepKey] == .probe(after: .seconds(120)))
    #expect(demands[staleKey] == .probe(after: .seconds(30)))
    #expect(demands[staleSightingAsleepKey] == .probe(after: .seconds(120)))
    #expect(demands[unknownAsleepTimeKey] == .probe(after: .seconds(600)))
    // Only a due probe or a directory sighting event (which moves it to idle) wakes it.
    #expect(demands[wokenKey] == .probe(after: .seconds(600)))
  }

  @Test func unreachableEntriesUseProbeBackoffAndRespectDialCapWhenDue() {
    let unreachableFilterKey = GatewayEntryKey()
    let unreachableLastUsedKey = GatewayEntryKey()
    let idleKey1 = GatewayEntryKey()
    let idleKey2 = GatewayEntryKey()
    let idleKey3 = GatewayEntryKey()

    // Unreachable entries whose probe has not fired yet must stay on probe backoff (never immediate .live).
    let waitingEntries = [
      GatewayPolicyEntry(
        key: unreachableFilterKey, gatewayID: Self.gwA, status: .unreachable, probeBackoff: 1),
      GatewayPolicyEntry(
        key: unreachableLastUsedKey, gatewayID: Self.gwB, status: .unreachable, probeBackoff: 0),
      GatewayPolicyEntry(key: idleKey1, gatewayID: Self.gwC, status: .idle),
      GatewayPolicyEntry(key: idleKey2, gatewayID: Self.gwD, status: .idle),
      GatewayPolicyEntry(key: idleKey3, status: .idle),
    ]

    let waitingDemands = GatewayConnectionPolicy.decide(
      entries: waitingEntries,
      foreground: true,
      cost: .unconstrained,
      focus: [Self.gwA],
      nowMs: Self.nowMs,
      filterTarget: Self.gwA,
      lastUsed: Self.gwB
    )

    #expect(waitingDemands[unreachableFilterKey] == .probe(after: .seconds(120)))
    #expect(waitingDemands[unreachableLastUsedKey] == .probe(after: .seconds(30)))
    // Both connect slots remain available for idle entries (2 of the 3 idle entries launch).
    let launchedIdleCount = [idleKey1, idleKey2, idleKey3].filter { waitingDemands[$0] == .live }.count
    #expect(launchedIdleCount == GatewayConnectionPolicy.maxConcurrentConnecting)

    // When unreachable entries ARE probe-due, they compete for the 2-dial cap and defer (via .probe) when over cap.
    let connectingKey = GatewayEntryKey()
    let dueEntries = [
      GatewayPolicyEntry(key: connectingKey, gatewayID: Self.gwC, status: .connecting),
      GatewayPolicyEntry(
        key: unreachableFilterKey, gatewayID: Self.gwA, status: .unreachable,
        probeBackoff: 1, isProbeDue: true),
      GatewayPolicyEntry(
        key: unreachableLastUsedKey, gatewayID: Self.gwB, status: .unreachable,
        probeBackoff: 1, isProbeDue: true),
    ]

    let dueDemands = GatewayConnectionPolicy.decide(
      entries: dueEntries,
      foreground: true,
      cost: .unconstrained,
      focus: [Self.gwA],
      nowMs: Self.nowMs,
      filterTarget: Self.gwA,
      lastUsed: Self.gwB
    )

    #expect(dueDemands[connectingKey] == .live)
    #expect(dueDemands[unreachableFilterKey] == .live)
    #expect(dueDemands[unreachableLastUsedKey] == .probe(after: .seconds(120)))
  }

  @Test func alreadyConnectingEntriesAreNeverDemotedToIdle() {
    let connectingKey1 = GatewayEntryKey()
    let connectingKey2 = GatewayEntryKey()
    let highPriorityIdleKey = GatewayEntryKey()

    let entries = [
      GatewayPolicyEntry(key: connectingKey1, gatewayID: Self.gwC, status: .connecting),
      GatewayPolicyEntry(key: connectingKey2, gatewayID: Self.gwD, status: .connecting),
      GatewayPolicyEntry(key: highPriorityIdleKey, gatewayID: Self.gwA, status: .idle),
    ]

    let demands = GatewayConnectionPolicy.decide(
      entries: entries,
      foreground: true,
      cost: .unconstrained,
      focus: [Self.gwA],
      nowMs: Self.nowMs,
      filterTarget: Self.gwA
    )

    #expect(demands[connectingKey1] == .live)
    #expect(demands[connectingKey2] == .live)
    #expect(demands[highPriorityIdleKey] == .idle)
  }

  @Test func restrictedNetworkKeepsFocusedAndPendingLiveAndEvictsUnfocused() {
    let focusedKey = GatewayEntryKey()
    let pendingKey = GatewayEntryKey()
    let unrefreshedKey = GatewayEntryKey()
    let refreshedKey = GatewayEntryKey()
    let recentUnfocusedKey = GatewayEntryKey()
    let evictedUnfocusedKey = GatewayEntryKey()

    let entries = [
      GatewayPolicyEntry(key: focusedKey, gatewayID: Self.gwA, status: .connected),
      GatewayPolicyEntry(
        key: pendingKey, gatewayID: Self.gwB, status: .connected, hasPendingSends: true),
      GatewayPolicyEntry(
        key: unrefreshedKey, gatewayID: Self.gwC, status: .idle, hasRefreshedOnce: false),
      GatewayPolicyEntry(
        key: refreshedKey, gatewayID: Self.gwD, status: .idle, hasRefreshedOnce: true),
      GatewayPolicyEntry(
        key: recentUnfocusedKey, status: .connected, hasRefreshedOnce: true,
        unfocusedSinceMs: Self.nowMs - (5 * 60 * 1_000)),
      GatewayPolicyEntry(
        key: evictedUnfocusedKey, status: .connected, hasRefreshedOnce: true,
        unfocusedSinceMs: Self.nowMs - GatewayConnectionPolicy.idleEvictionWindowMs),
    ]

    let demands = GatewayConnectionPolicy.decide(
      entries: entries,
      foreground: true,
      cost: NetworkCost(isLowPowerMode: true),
      focus: [Self.gwA],
      nowMs: Self.nowMs
    )

    #expect(demands[focusedKey] == .live)
    #expect(demands[pendingKey] == .live)
    #expect(demands[unrefreshedKey] == .live)
    #expect(demands[refreshedKey] == .idle)
    #expect(demands[recentUnfocusedKey] == .live)
    #expect(demands[evictedUnfocusedKey] == .idle)
  }

  @Test func terminalStatesStayIdle() {
    let refusedKey = GatewayEntryKey()
    let changedKey = GatewayEntryKey()
    let entries = [
      GatewayPolicyEntry(key: refusedKey, gatewayID: Self.gwA, status: .refused),
      GatewayPolicyEntry(key: changedKey, gatewayID: Self.gwB, status: .identityChanged),
    ]

    let demands = GatewayConnectionPolicy.decide(
      entries: entries,
      foreground: true,
      cost: .unconstrained,
      focus: [Self.gwA, Self.gwB],
      nowMs: Self.nowMs
    )

    #expect(demands == [refusedKey: .idle, changedKey: .idle])
  }

  @Test func probeCycleWithStaleDirectoryGrowsBackoffAcrossRealEvents() {
    let key = GatewayEntryKey()
    let staleDirectoryMs = Self.nowMs - GatewayConnectionPolicy.awakeWindowMs - 60_000

    // Start from a previously connected entry so remounts show .reconnecting.
    var state = GatewayEntryState(phase: .idle, mount: 0)
    _ = GatewayEntryMachine.reduce(&state, .demand(.live))
    _ = GatewayEntryMachine.reduce(&state, .connected(mount: 1, gatewayID: Self.gwA))

    func policyEntry(nowMs: UInt64) -> GatewayPolicyEntry {
      GatewayPolicyEntry(
        key: key,
        gatewayID: state.gatewayID,
        status: state.connectionState,
        directoryUpdatedAtMs: staleDirectoryMs,
        asleepSinceMs: state.asleepSinceMs,
        probeBackoff: state.probeBackoff,
        isProbeDue: state.isProbeDue
      )
    }

    // Cycle 1: away(atMs: now) -> backoff 1, probe 30s (token 1).
    let away1 = GatewayEntryMachine.reduce(&state, .away(mount: 1, atMs: Self.nowMs))
    #expect(state.phase == .asleep)
    #expect(state.probeBackoff == 1)
    #expect(away1 == [.closeMount, .probe(after: .seconds(30), token: 1)])

    // Probe 1 fires -> marks probe due; policy grants .live -> mount 2 (.reconnecting).
    let t1 = Self.nowMs + 30_000
    let due1 = GatewayEntryMachine.reduce(&state, .probeDue(token: 1))
    #expect(due1.isEmpty)
    #expect(state.isProbeDue == true)
    let demandForProbe2 = GatewayConnectionPolicy.decide(
      entries: [policyEntry(nowMs: t1)],
      foreground: true,
      cost: .unconstrained,
      focus: [],
      nowMs: t1
    )
    #expect(demandForProbe2[key] == .live)
    let remount2 = GatewayEntryMachine.reduce(&state, .demand(demandForProbe2[key]!))
    #expect(remount2 == [.mount(version: 2)])
    #expect(state.connectionState == .reconnecting)

    // Policy decide with 6-min-old directory MUST keep the in-flight probe mount .live.
    let demandDuringProbe2 = GatewayConnectionPolicy.decide(
      entries: [policyEntry(nowMs: t1)],
      foreground: true,
      cost: .unconstrained,
      focus: [],
      nowMs: t1
    )
    #expect(demandDuringProbe2[key] == .live)
    let applyDuringProbe2 = GatewayEntryMachine.reduce(&state, .demand(demandDuringProbe2[key]!))
    #expect(applyDuringProbe2.isEmpty)
    #expect(state.connectionState == .reconnecting)

    // Cycle 2: mount 2 reports away -> backoff 2, probe 120s (token 2).
    let away2 = GatewayEntryMachine.reduce(&state, .away(mount: 2, atMs: t1))
    #expect(state.phase == .asleep)
    #expect(state.probeBackoff == 2)
    #expect(away2 == [.closeMount, .probe(after: .seconds(120), token: 2)])

    // Probe 2 fires -> policy grants .live -> mount 3 (.reconnecting), decide keeps it .live.
    let t2 = t1 + 120_000
    _ = GatewayEntryMachine.reduce(&state, .probeDue(token: 2))
    let demandForProbe3 = GatewayConnectionPolicy.decide(
      entries: [policyEntry(nowMs: t2)],
      foreground: true,
      cost: .unconstrained,
      focus: [],
      nowMs: t2
    )
    #expect(demandForProbe3[key] == .live)
    let remount3 = GatewayEntryMachine.reduce(&state, .demand(demandForProbe3[key]!))
    #expect(remount3 == [.mount(version: 3)])
    let demandDuringProbe3 = GatewayConnectionPolicy.decide(
      entries: [policyEntry(nowMs: t2)],
      foreground: true,
      cost: .unconstrained,
      focus: [],
      nowMs: t2
    )
    #expect(demandDuringProbe3[key] == .live)
    #expect(GatewayEntryMachine.reduce(&state, .demand(demandDuringProbe3[key]!)).isEmpty)

    // Cycle 3: mount 3 reports away -> backoff clamped at 2, probe 600s (token 3).
    let away3 = GatewayEntryMachine.reduce(&state, .away(mount: 3, atMs: t2))
    #expect(state.phase == .asleep)
    #expect(state.probeBackoff == 2)
    #expect(away3 == [.closeMount, .probe(after: .seconds(600), token: 3)])
  }

  @Test func pressReconnectWithStaleDirectoryStaysLiveOnNextDecide() {
    let key = GatewayEntryKey()
    let staleDirectoryMs = Self.nowMs - GatewayConnectionPolicy.awakeWindowMs - 60_000

    var state = GatewayEntryState(phase: .idle, mount: 0, gatewayID: Self.gwA)
    _ = GatewayEntryMachine.reduce(&state, .demand(.live))
    _ = GatewayEntryMachine.reduce(&state, .away(mount: 1, atMs: Self.nowMs))
    #expect(state.phase == .asleep)

    // User presses reconnect -> mount 2 (.connecting), backoff reset.
    let reconnectEffects = GatewayEntryMachine.reduce(&state, .pressReconnect)
    #expect(reconnectEffects == [.mount(version: 2)])
    #expect(state.connectionState == .connecting)

    let entry = GatewayPolicyEntry(
      key: key,
      gatewayID: Self.gwA,
      status: state.connectionState,
      directoryUpdatedAtMs: staleDirectoryMs,
      asleepSinceMs: state.asleepSinceMs,
      probeBackoff: state.probeBackoff
    )

    // Both unconstrained and restricted-focused must keep the explicit reconnect .live.
    let unconstrained = GatewayConnectionPolicy.decide(
      entries: [entry],
      foreground: true,
      cost: .unconstrained,
      focus: [],
      nowMs: Self.nowMs
    )
    #expect(unconstrained[key] == .live)
    #expect(GatewayEntryMachine.reduce(&state, .demand(unconstrained[key]!)).isEmpty)

    let restrictedFocused = GatewayConnectionPolicy.decide(
      entries: [entry],
      foreground: true,
      cost: NetworkCost(isLowPowerMode: true),
      focus: [Self.gwA],
      nowMs: Self.nowMs
    )
    #expect(restrictedFocused[key] == .live)
    #expect(GatewayEntryMachine.reduce(&state, .demand(restrictedFocused[key]!)).isEmpty)
  }

  @Test func launchWithStaleDirectoryStillDialsOnceWhenProbeFires() {
    let key = GatewayEntryKey()
    let staleDirectoryMs = Self.nowMs - GatewayConnectionPolicy.awakeWindowMs - 60_000

    // Launch: idle entry with a stale directory sighting.
    var state = GatewayEntryState(phase: .idle, mount: 0, gatewayID: Self.gwA)

    let initialDemands = GatewayConnectionPolicy.decide(
      entries: [
        GatewayPolicyEntry(
          key: key,
          gatewayID: Self.gwA,
          status: state.connectionState,
          directoryUpdatedAtMs: staleDirectoryMs,
          probeBackoff: state.probeBackoff
        )
      ],
      foreground: true,
      cost: .unconstrained,
      focus: [],
      nowMs: Self.nowMs
    )
    #expect(initialDemands[key] == .probe(after: .seconds(30)))

    let probeEffects = GatewayEntryMachine.reduce(&state, .demand(initialDemands[key]!))
    #expect(state.phase == .asleep)
    #expect(probeEffects == [.probe(after: .seconds(30), token: 1)])

    // When the probe fires, policy grants a dial slot and the entry dials mount 1 and stays live
    // through decide, allowing a Mac with a late directory heartbeat to connect over the relay.
    let dueEffects = GatewayEntryMachine.reduce(&state, .probeDue(token: 1))
    #expect(dueEffects.isEmpty)
    #expect(state.isProbeDue == true)

    let probeGrantDemands = GatewayConnectionPolicy.decide(
      entries: [
        GatewayPolicyEntry(
          key: key,
          gatewayID: Self.gwA,
          status: state.connectionState,
          directoryUpdatedAtMs: staleDirectoryMs,
          probeBackoff: state.probeBackoff,
          isProbeDue: state.isProbeDue
        )
      ],
      foreground: true,
      cost: .unconstrained,
      focus: [],
      nowMs: Self.nowMs + 30_000
    )
    #expect(probeGrantDemands[key] == .live)

    let dialEffects = GatewayEntryMachine.reduce(&state, .demand(probeGrantDemands[key]!))
    #expect(dialEffects == [.mount(version: 1)])
    #expect(state.connectionState == .connecting)

    let duringDialDemands = GatewayConnectionPolicy.decide(
      entries: [
        GatewayPolicyEntry(
          key: key,
          gatewayID: Self.gwA,
          status: state.connectionState,
          directoryUpdatedAtMs: staleDirectoryMs,
          probeBackoff: state.probeBackoff
        )
      ],
      foreground: true,
      cost: .unconstrained,
      focus: [],
      nowMs: Self.nowMs + 30_000
    )
    #expect(duringDialDemands[key] == .live)
    #expect(GatewayEntryMachine.reduce(&state, .demand(duringDialDemands[key]!)).isEmpty)

    _ = GatewayEntryMachine.reduce(&state, .identifying(mount: 1))
    let duringIdentifying = GatewayConnectionPolicy.decide(
      entries: [
        GatewayPolicyEntry(
          key: key,
          gatewayID: Self.gwA,
          status: state.connectionState,
          directoryUpdatedAtMs: staleDirectoryMs,
          probeBackoff: state.probeBackoff
        )
      ],
      foreground: true,
      cost: .unconstrained,
      focus: [],
      nowMs: Self.nowMs + 31_000
    )
    #expect(duringIdentifying[key] == .live)

    _ = GatewayEntryMachine.reduce(&state, .connected(mount: 1, gatewayID: Self.gwA))
    #expect(state.connectionState == .connected)
  }
}
