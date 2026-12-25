import Foundation
import Testing

@testable import NessaFeatures

@Suite struct GatewayLivenessTests {
  static let gwA = GatewayID(rawValue: "gw-a")!

  struct Sim {
    var state = GatewayEntryState()
    let key = GatewayEntryKey()
    var dir: UInt64?
    var log: [String] = []
    var mounts = 0
    var probes: [(Duration, Int)] = []

    mutating func send(_ e: GatewayEntryEvent) {
      let fx = GatewayEntryMachine.reduce(&state, e)
      record(e, fx)
    }

    mutating func record(_ e: GatewayEntryEvent, _ fx: [GatewayEntryEffect]) {
      for f in fx {
        if case .mount = f { mounts += 1 }
        if case .probe(let d, let t) = f { probes.append((d, t)) }
      }
      log.append(
        "\(e) -> \(fx) phase=\(state.phase) b=\(state.probeBackoff) since=\(String(describing: state.asleepSinceMs))"
      )
    }

    func entry(refreshed: Bool = false) -> GatewayPolicyEntry {
      GatewayPolicyEntry(
        key: key,
        gatewayID: state.gatewayID ?? GatewayLivenessTests.gwA,
        status: state.connectionState,
        directoryUpdatedAtMs: dir,
        asleepSinceMs: state.asleepSinceMs,
        probeBackoff: state.probeBackoff,
        isProbeDue: state.isProbeDue,
        hasRefreshedOnce: refreshed
      )
    }

    /// Runs decide+apply until fixpoint (as a reactive app would), max n rounds.
    mutating func settle(
      now: UInt64,
      cost: NetworkCost = .unconstrained,
      focus: Set<GatewayID> = [],
      n: Int = 5,
      refreshed: Bool = false
    ) {
      for _ in 0..<n {
        let d = GatewayConnectionPolicy.decide(
          entries: [entry(refreshed: refreshed)],
          foreground: true,
          cost: cost,
          focus: focus,
          nowMs: now
        )[key]!
        let fx = GatewayEntryMachine.reduce(&state, .demand(d))
        record(.demand(d), fx)
        if fx.isEmpty { return }
      }
    }
  }

  // Stale launch schedules 30s, then subsequent away cycles back off 2m -> 10m -> 10m (clamped).
  @Test func staleLaunchBackoffGrowsWithoutDouble30sWait() {
    let now: UInt64 = 10_000_000
    var s = Sim()
    s.dir = now - 66 * 60_000
    s.settle(now: now)  // launch, stale -> probe 30s, backoff bumped to 1
    #expect(s.state.phase == .asleep)
    var t = now
    for _ in 0..<4 {
      let tok = s.probes.last!.1
      s.send(.probeDue(token: tok))
      s.settle(now: t)
      #expect(s.state.connectionState == .connecting || s.state.connectionState == .reconnecting)
      s.send(.away(mount: s.state.mount, atMs: t))
      s.settle(now: t)
      t += 60_000
    }
    #expect(
      s.probes.map(\.0) == [.seconds(30), .seconds(120), .seconds(600), .seconds(600), .seconds(600)]
    )
    #expect(s.state.probeBackoff == GatewayEntryMachine.probeSchedule.count - 1)
  }

  // pressReconnect with stale dir stays live even after decide.
  @Test func pressReconnectStale() {
    let now: UInt64 = 10_000_000
    var s = Sim()
    s.dir = now - 66 * 60_000
    s.settle(now: now)
    s.send(.pressReconnect)
    s.settle(now: now)
    #expect(s.state.phase == .connecting)
    s.settle(now: now, cost: NetworkCost(isLowPowerMode: true), focus: [Self.gwA])
    #expect(s.state.phase == .connecting)
  }

  // B1: Unreachable (non-away failure) with FRESH directory must back off via probe, not hot-loop.
  @Test func unreachableFreshDirectoryDoesNotHotLoop() {
    let now: UInt64 = 10_000_000
    var s = Sim()
    s.dir = now - 60_000
    s.settle(now: now)
    #expect(s.mounts == 1)
    for _ in 0..<20 {
      s.send(.lost(mount: s.state.mount, failure: .unreachable))
      s.settle(now: now)
    }
    #expect(s.mounts == 1, "unreachable remounts immediately with no backoff: \(s.mounts) mounts in 0 ms")
    #expect(s.state.phase == .unreachable)
    #expect(s.state.scheduledProbeDelay == .seconds(30))
  }

  // B4: Unreachable with STALE directory must back off 30s -> 2m -> 10m (clamped).
  @Test func unreachableStaleDirectoryBacksOff() {
    let now: UInt64 = 10_000_000
    var s = Sim()
    s.dir = now - 66 * 60_000
    s.settle(now: now)
    for _ in 0..<4 {
      s.send(.probeDue(token: s.probes.last!.1))
      s.settle(now: now)
      s.send(.lost(mount: s.state.mount, failure: .unreachable))
      s.settle(now: now)
    }
    #expect(
      s.probes.map(\.0) == [.seconds(30), .seconds(120), .seconds(600), .seconds(600), .seconds(600)],
      "backoff stuck for stale+unreachable: \(s.probes.map(\.0))"
    )
    #expect(s.state.probeBackoff == GatewayEntryMachine.probeSchedule.count - 1)
  }

  // B3: Restricted network, unfocused, not yet refreshed, directory fresh but older than away.
  @Test func restrictedUnfocusedAwayDoesNotLoop() {
    let now: UInt64 = 10_000_000
    var s = Sim()
    s.dir = now - 60_000
    let cost = NetworkCost(isExpensive: true)
    s.settle(now: now, cost: cost)
    #expect(s.state.phase == .connecting)
    for _ in 0..<10 {
      s.send(.away(mount: s.state.mount, atMs: now))
      s.settle(now: now, cost: cost)
    }
    #expect(s.mounts == 1, "away Mac re-dialled \(s.mounts) times at 0 ms on restricted network")
    #expect(s.state.phase == .idle)
  }

  // B2: Launch cap: 3 unreachable entries + 2 idle candidates must not exceed 2 concurrent dials.
  @Test func launchCapWithUnreachableEntries() {
    let now: UInt64 = 10_000_000
    var entries: [GatewayPolicyEntry] = []
    for i in 0..<3 {
      entries.append(
        GatewayPolicyEntry(
          key: GatewayEntryKey(),
          gatewayID: GatewayID(rawValue: "u\(i)")!,
          status: .unreachable,
          directoryUpdatedAtMs: now - 1_000
        )
      )
    }
    for i in 0..<2 {
      entries.append(
        GatewayPolicyEntry(
          key: GatewayEntryKey(),
          gatewayID: GatewayID(rawValue: "i\(i)")!,
          status: .idle,
          directoryUpdatedAtMs: now - 1_000
        )
      )
    }
    let d = GatewayConnectionPolicy.decide(
      entries: entries,
      foreground: true,
      cost: .unconstrained,
      focus: [],
      nowMs: now
    )
    let dials = d.values.filter { $0 == .live }.count
    #expect(dials <= GatewayConnectionPolicy.maxConcurrentConnecting)
  }

  // Valid tokens after reset paths.
  @Test func tokensAfterResets() {
    let now: UInt64 = 10_000_000
    var s = Sim()
    s.dir = now - 66 * 60_000
    s.settle(now: now)
    let old = s.probes.last!.1
    s.send(.foreground)
    s.settle(now: now)
    let fresh = s.probes.last!.1
    #expect(fresh != old)
    s.send(.probeDue(token: old))
    s.settle(now: now)
    #expect(s.state.phase == .asleep)
    s.send(.probeDue(token: fresh))
    s.settle(now: now)
    #expect(s.state.phase == .connecting)
    // away nil atMs keeps since
    s.send(.away(mount: s.state.mount, atMs: 500))
    s.send(.probeDue(token: s.probes.last!.1))
    s.settle(now: now)
    s.send(.lost(mount: s.state.mount, failure: .away, atMs: nil))
    #expect(s.state.asleepSinceMs == 500)
    s.send(.probeDue(token: s.probes.last!.1))
    s.settle(now: now)
    s.send(.away(mount: s.state.mount, atMs: nil))
    #expect(s.state.asleepSinceMs == 500)
    // Shorter policy probe reschedules; old longer timer token ignored, new honored.
    let longTok = s.probes.last!.1
    s.send(.demand(.probe(after: .seconds(1))))
    let shortTok = s.probes.last!.1
    s.send(.probeDue(token: longTok))
    s.settle(now: now)
    #expect(s.state.phase == .asleep)
    s.send(.probeDue(token: shortTok))
    s.settle(now: now)
    #expect(s.state.phase == .connecting)
  }

  @Test func admitThreeClaimants() {
    let a = GatewayEntryKey()
    let b = GatewayEntryKey()
    let c = GatewayEntryKey()
    let d = GatewayEntryKey()
    var reg = GatewayRegistryState(entries: [
      GatewayRegistryEntry(key: a, source: .address("a"), gatewayID: Self.gwA, status: .asleep, linkedAtMs: 5),
      GatewayRegistryEntry(key: b, source: .address("b"), gatewayID: Self.gwA, status: .idle, linkedAtMs: 9),
      GatewayRegistryEntry(key: c, source: .address("c"), gatewayID: Self.gwA, status: .connected, linkedAtMs: 1),
      GatewayRegistryEntry(key: d, source: .address("d"), status: .identifying, linkedAtMs: 100),
    ])
    let r = reg.admit(d, reported: Self.gwA)
    #expect(
      r == .duplicate(
        keep: c,
        retire: [a, b, d].sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
      )
    )
    #expect(reg.entries.count == 1)
    #expect(GatewayID(rawValue: "local") == nil)
    #expect(GatewayID(rawValue: "Local") != nil)
  }

  // MARK: - Multi-entry simulator & liveness invariants

  // Asleep Macs whose directory looks newer than their away must not take dial slots they
  // never use, starving a Mac that is ready to dial.
  @Test func asleepEntriesDoNotHoldDialSlotsFromReadyMacs() {
    let now: UInt64 = 10_000_000
    let seen = now - 1_000
    var sim = MultiSim(count: 3, dirs: [seen, seen, nil])
    for idx in 0..<2 {
      sim.send(idx, .directorySighting(updatedAtMs: seen, nowMs: now))
      sim.send(idx, .demand(.live))
      sim.send(idx, .connected(mount: sim.slots[idx].state.mount, gatewayID: sim.slots[idx].id))
      sim.send(idx, .away(mount: sim.slots[idx].state.mount, atMs: seen - 10))
    }
    sim.settle(now: now)
    #expect(sim.slots[0].state.phase == .asleep)
    #expect(sim.slots[1].state.phase == .asleep)
    #expect(sim.slots[2].mounts == 1)
    #expect(sim.inFlightDialCount == 1)
  }

  struct MultiSim {
    struct Slot {
      let key = GatewayEntryKey()
      let id: GatewayID
      var state = GatewayEntryState()
      var dir: UInt64?
      var refreshed: Bool = false
      var unfocusedSinceMs: UInt64?
      var mounts: Int = 0
      var mountsSinceReset: Int = 0
      var activeProbeToken: Int?
    }

    var slots: [Slot]

    init(count: Int, dirs: [UInt64?]) {
      self.slots = (0..<count).map { idx in
        Slot(
          id: GatewayID(rawValue: "gw-\(idx)")!,
          dir: idx < dirs.count ? dirs[idx] : nil
        )
      }
    }

    var inFlightDialCount: Int {
      slots.filter {
        switch $0.state.connectionState {
        case .connecting, .identifying, .reconnecting: return true
        default: return false
        }
      }.count
    }

    mutating func send(_ index: Int, _ event: GatewayEntryEvent) {
      let fx = GatewayEntryMachine.reduce(&slots[index].state, event)
      applyEffects(index, fx)
    }

    private mutating func applyEffects(_ index: Int, _ fx: [GatewayEntryEffect]) {
      for f in fx {
        switch f {
        case .mount:
          slots[index].mounts += 1
          slots[index].mountsSinceReset += 1
          slots[index].activeProbeToken = nil
        case .probe(_, let token):
          slots[index].activeProbeToken = token
        case .closeMount, .retire, .remove:
          break
        }
      }
    }

    /// Runs policy decide + machine apply across all entries until fixpoint.
    /// Returns true if fixpoint was reached within `maxRounds`.
    @discardableResult
    mutating func settle(
      now: UInt64,
      foreground: Bool = true,
      cost: NetworkCost = .unconstrained,
      focus: Set<GatewayID> = [],
      filterTarget: GatewayID? = nil,
      lastUsed: GatewayID? = nil,
      maxRounds: Int = 10
    ) -> Bool {
      for _ in 0..<maxRounds {
        let policyEntries = slots.map { slot in
          GatewayPolicyEntry(
            key: slot.key,
            gatewayID: slot.state.gatewayID ?? slot.id,
            status: slot.state.connectionState,
            directoryUpdatedAtMs: slot.dir,
            asleepSinceMs: slot.state.asleepSinceMs,
            probeBackoff: slot.state.probeBackoff,
            isProbeDue: slot.state.isProbeDue,
            hasRefreshedOnce: slot.refreshed,
            unfocusedSinceMs: slot.unfocusedSinceMs
          )
        }
        let demands = GatewayConnectionPolicy.decide(
          entries: policyEntries,
          foreground: foreground,
          cost: cost,
          focus: focus,
          nowMs: now,
          filterTarget: filterTarget,
          lastUsed: lastUsed
        )
        var anyEffect = false
        for idx in slots.indices {
          let demand = demands[slots[idx].key]!
          let fx = GatewayEntryMachine.reduce(&slots[idx].state, .demand(demand))
          if !fx.isEmpty {
            anyEffect = true
            applyEffects(idx, fx)
          }
        }
        if !anyEffect { return true }
      }
      return false
    }
  }

  struct SeededRNG {
    private var state: UInt64

    init(seed: UInt64) {
      self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    mutating func next() -> UInt64 {
      state &+= 0x9E37_79B9_7F4A_7C15
      var z = state
      z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
      z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
      return z ^ (z >> 31)
    }

    mutating func int(in range: Range<Int>) -> Int {
      range.lowerBound + Int(next() % UInt64(range.count))
    }

    mutating func bool() -> Bool {
      (next() & 1) == 1
    }
  }

  // Probe remount over the 2-dial cap is deferred (kept scheduled/due) and dials once a slot opens.
  @Test func deferredProbeMountsWhenDialSlotOpens() {
    let now: UInt64 = 10_000_000
    var sim = MultiSim(count: 3, dirs: [now - 1_000, now - 1_000, now - 1_000])

    // First settle launches entries 0 and 1 (fills the 2-dial cap) via deterministic priority.
    let settled1 = sim.settle(
      now: now, filterTarget: sim.slots[0].id, lastUsed: sim.slots[1].id)
    #expect(settled1)
    #expect(sim.inFlightDialCount == 2)
    #expect(sim.slots[0].state.phase == .connecting)
    #expect(sim.slots[1].state.phase == .connecting)

    // Entry 0 fails unreachable -> schedules probe (token 1), freeing a slot for entry 2.
    sim.send(0, .lost(mount: sim.slots[0].state.mount, failure: .unreachable, atMs: now))
    #expect(sim.slots[0].state.phase == .unreachable)
    #expect(sim.slots[0].state.scheduledProbeDelay == .seconds(30))
    let probeToken0 = sim.slots[0].activeProbeToken!

    let settled2 = sim.settle(now: now)
    #expect(settled2)
    // Now entries 1 and 2 are dialing (inFlightDialCount == 2).
    #expect(sim.inFlightDialCount == 2)
    #expect(sim.slots[1].state.phase == .connecting)
    #expect(sim.slots[2].state.phase == .connecting)

    // Entry 0's probe fires while 2 dials are already in flight -> MUST be deferred, not dropped!
    sim.send(0, .probeDue(token: probeToken0))
    let settled3 = sim.settle(now: now + 30_000)
    #expect(settled3)
    #expect(sim.inFlightDialCount == 2)
    #expect(sim.slots[0].state.phase == .unreachable)
    #expect(sim.slots[0].state.isProbeDue == true)
    #expect(sim.slots[0].state.scheduledProbeDelay != nil)
    #expect(sim.slots[0].mounts == 1)

    // Entry 1 finishes connecting -> opens a dial slot -> entry 0 immediately mounts!
    sim.send(1, .connected(mount: sim.slots[1].state.mount, gatewayID: sim.slots[1].id))
    let settled4 = sim.settle(now: now + 31_000)
    #expect(settled4)
    #expect(sim.inFlightDialCount == 2)
    #expect(sim.slots[0].state.phase == .connecting)
    #expect(sim.slots[0].state.isProbeDue == false)
    #expect(sim.slots[0].mounts == 2)
  }

  // Unreachable entry remounts ONLY on probeDue, foreground, pressReconnect, or newer directory sighting.
  @Test func unreachableRemountsOnlyOnProbeDueOrReset() {
    let now: UInt64 = 10_000_000
    var s = Sim()
    s.dir = now - 60_000
    s.settle(now: now)
    #expect(s.mounts == 1)

    s.send(.lost(mount: s.state.mount, failure: .unreachable, atMs: now))
    #expect(s.state.phase == .unreachable)
    #expect(s.state.scheduledProbeDelay == .seconds(30))

    // Direct .demand(.live) does NOT remount an unreachable entry without isProbeDue.
    s.send(.demand(.live))
    #expect(s.state.phase == .unreachable)
    #expect(s.mounts == 1)

    // Stale directory sighting (<= asleepSinceMs) does NOT wake it.
    s.send(.directorySighting(updatedAtMs: now))
    s.settle(now: now)
    #expect(s.state.phase == .unreachable)
    #expect(s.mounts == 1)

    // Newer directory sighting wakes unreachable -> idle -> mounts on settle.
    s.dir = now + 1
    s.send(.directorySighting(updatedAtMs: now + 1))
    #expect(s.state.phase == .idle)
    #expect(s.state.probeBackoff == 0)
    s.settle(now: now + 1)
    #expect(s.state.phase == .connecting)
    #expect(s.mounts == 2)

    // Unreachable again -> .foreground resets and wakes.
    s.send(.lost(mount: s.state.mount, failure: .unreachable, atMs: now + 2))
    #expect(s.state.phase == .unreachable)
    s.send(.foreground)
    #expect(s.state.phase == .idle)
    #expect(s.state.probeBackoff == 0)
    s.settle(now: now + 2)
    #expect(s.state.phase == .connecting)
    #expect(s.mounts == 3)

    // Unreachable again -> .pressReconnect remounts immediately and resets backoff.
    s.send(.lost(mount: s.state.mount, failure: .unreachable, atMs: now + 3))
    #expect(s.state.phase == .unreachable)
    s.send(.pressReconnect)
    #expect(s.state.phase == .connecting)
    #expect(s.state.probeBackoff == 0)
    #expect(s.mounts == 4)
  }

  // Restricted + unfocused must not loop even when away/unreachable omit atMs.
  @Test func restrictedUnfocusedNilTimestampAwayAndUnreachableDoNotLoop() {
    let now: UInt64 = 10_000_000
    let cost = NetworkCost(isExpensive: true)

    var awaySim = Sim()
    awaySim.dir = now - 60_000
    awaySim.settle(now: now, cost: cost)
    #expect(awaySim.mounts == 1)
    for _ in 0..<5 {
      awaySim.send(.away(mount: awaySim.state.mount, atMs: nil))
      awaySim.settle(now: now, cost: cost)
    }
    #expect(awaySim.mounts == 1)
    #expect(awaySim.state.phase == .idle)

    var unreachSim = Sim()
    unreachSim.dir = now - 60_000
    unreachSim.settle(now: now, cost: cost)
    #expect(unreachSim.mounts == 1)
    for _ in 0..<5 {
      unreachSim.send(.lost(mount: unreachSim.state.mount, failure: .unreachable, atMs: nil))
      unreachSim.settle(now: now, cost: cost)
    }
    #expect(unreachSim.mounts == 1)
    #expect(unreachSim.state.phase == .idle)
  }

  // Liveness invariants across many seeded random sequences at constant nowMs (no time advance, no resets):
  // 1. No entry mounts more than once.
  // 2. Concurrent in-flight dials never exceed maxConcurrentConnecting (2).
  // 3. No entry ends asleep or unreachable without a scheduled probe.
  // 4. probeBackoff stays clamped to [0, probeSchedule.count - 1].
  // 5. decide+apply always reaches fixpoint.
  @Test func livenessInvariantsAtConstantNowMsAcrossRandomSequences() {
    let now: UInt64 = 10_000_000
    let maxBackoff = GatewayEntryMachine.probeSchedule.count - 1

    for seed: UInt64 in 1...30 {
      var rng = SeededRNG(seed: seed)
      let dirs: [UInt64?] = (0..<5).map { _ in
        switch rng.int(in: 0..<3) {
        case 0: return now - 60_000  // fresh
        case 1: return now - 66 * 60_000  // stale
        default: return nil  // unknown
        }
      }
      var sim = MultiSim(count: 5, dirs: dirs)
      for (idx, dir) in dirs.enumerated() {
        if let dir { sim.send(idx, .directorySighting(updatedAtMs: dir, nowMs: now)) }
      }

      for _ in 0..<60 {
        let cost = NetworkCost(
          isExpensive: rng.bool(),
          isConstrained: rng.bool(),
          isLowPowerMode: rng.bool()
        )
        var focus = Set<GatewayID>()
        for slot in sim.slots where rng.bool() {
          focus.insert(slot.id)
        }

        let idx = rng.int(in: 0..<sim.slots.count)
        let mount = sim.slots[idx].state.mount
        switch rng.int(in: 0..<7) {
        case 0:
          sim.send(idx, .identifying(mount: mount))
        case 1:
          sim.send(idx, .away(mount: mount, atMs: rng.bool() ? now : nil))
        case 2:
          sim.send(idx, .lost(mount: mount, failure: .unreachable, atMs: rng.bool() ? now : nil))
        case 3:
          sim.send(idx, .lost(mount: mount, failure: .other("timeout"), atMs: nil))
        case 4:
          sim.send(idx, .lost(mount: mount, failure: .away, atMs: rng.bool() ? now : nil))
        case 5:
          // Stale probe token must be ignored.
          sim.send(idx, .probeDue(token: sim.slots[idx].state.probeToken + 99))
        default:
          // Repeated directory sightings (fresh or stale, already seen) and sightings no
          // newer than the away must not wake the entry or cause remount loops.
          if rng.bool(), let dir = dirs[idx] {
            sim.send(idx, .directorySighting(updatedAtMs: dir, nowMs: now))
          } else if let since = sim.slots[idx].state.asleepSinceMs {
            sim.send(idx, .directorySighting(updatedAtMs: since, nowMs: now))
          }
        }

        let settled = sim.settle(now: now, foreground: true, cost: cost, focus: focus)
        #expect(settled, "seed \(seed) failed to reach fixpoint")
        #expect(
          sim.inFlightDialCount <= GatewayConnectionPolicy.maxConcurrentConnecting,
          "seed \(seed) exceeded dial cap: \(sim.inFlightDialCount)"
        )

        for slot in sim.slots {
          #expect(
            slot.mounts <= 1,
            "seed \(seed) entry \(slot.id.rawValue) mounted \(slot.mounts) times at constant nowMs"
          )
          #expect(
            slot.state.probeBackoff >= 0 && slot.state.probeBackoff <= maxBackoff,
            "seed \(seed) probeBackoff out of range: \(slot.state.probeBackoff)"
          )
          if slot.state.phase == .asleep || slot.state.phase == .unreachable {
            #expect(
              slot.state.scheduledProbeDelay != nil,
              "seed \(seed) entry \(slot.id.rawValue) is \(slot.state.phase) without a scheduled probe"
            )
          }
        }
      }
    }
  }

  // Full multi-entry lifecycle fuzz including time advances, probeDue firing, foreground/directory resets,
  // and connected transitions — asserting dial cap, probe scheduling, backoff clamp, and fixpoint.
  @Test func livenessInvariantsAcrossFullMultiEntryLifecycle() {
    let maxBackoff = GatewayEntryMachine.probeSchedule.count - 1

    for seed: UInt64 in 101...125 {
      var rng = SeededRNG(seed: seed)
      var now: UInt64 = 10_000_000
      let dirs: [UInt64?] = (0..<5).map { _ in
        switch rng.int(in: 0..<3) {
        case 0: return now - 60_000
        case 1: return now - 66 * 60_000
        default: return nil
        }
      }
      var sim = MultiSim(count: 5, dirs: dirs)

      for _ in 0..<80 {
        let cost = NetworkCost(
          isExpensive: rng.bool(),
          isConstrained: false,
          isLowPowerMode: rng.bool()
        )
        var focus = Set<GatewayID>()
        for slot in sim.slots where rng.bool() {
          focus.insert(slot.id)
        }

        let idx = rng.int(in: 0..<sim.slots.count)
        let mount = sim.slots[idx].state.mount
        switch rng.int(in: 0..<8) {
        case 0:
          sim.send(idx, .identifying(mount: mount))
        case 1:
          sim.send(idx, .connected(mount: mount, gatewayID: sim.slots[idx].id))
          if sim.slots[idx].state.phase == .connected {
            sim.slots[idx].refreshed = true
            sim.slots[idx].unfocusedSinceMs = now
          }
        case 2:
          sim.send(idx, .away(mount: mount, atMs: now))
        case 3:
          sim.send(idx, .lost(mount: mount, failure: .unreachable, atMs: now))
        case 4:
          sim.send(idx, .lost(mount: mount, failure: .denied))
        case 5:
          // Advance time and fire a valid probe timer if one is scheduled.
          now += 30_000
          if let tok = sim.slots[idx].activeProbeToken {
            sim.send(idx, .probeDue(token: tok))
          }
        case 6:
          // Foreground reset across all entries.
          for i in sim.slots.indices {
            sim.send(i, .foreground)
          }
        default:
          // Newer directory sighting for one entry.
          now += 5_000
          sim.slots[idx].dir = now
          sim.send(idx, .directorySighting(updatedAtMs: now))
        }

        let mountsBeforeSettle = sim.slots.map(\.mounts)
        let settled = sim.settle(now: now, foreground: true, cost: cost, focus: focus)
        #expect(settled, "seed \(seed) failed to reach fixpoint")
        #expect(
          sim.inFlightDialCount <= GatewayConnectionPolicy.maxConcurrentConnecting,
          "seed \(seed) exceeded dial cap: \(sim.inFlightDialCount)"
        )

        for (i, slot) in sim.slots.enumerated() {
          #expect(
            slot.mounts - mountsBeforeSettle[i] <= 1,
            "seed \(seed) entry \(slot.id.rawValue) mounted \(slot.mounts - mountsBeforeSettle[i]) times in a single settle"
          )
          #expect(
            slot.state.probeBackoff >= 0 && slot.state.probeBackoff <= maxBackoff,
            "seed \(seed) probeBackoff out of range: \(slot.state.probeBackoff)"
          )
          if slot.state.phase == .asleep || slot.state.phase == .unreachable {
            #expect(
              slot.state.scheduledProbeDelay != nil,
              "seed \(seed) entry \(slot.id.rawValue) is \(slot.state.phase) without a scheduled probe"
            )
          }
        }
      }
    }
  }
}
