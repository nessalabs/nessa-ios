import Foundation
import Testing

@testable import NessaFeatures

@Suite struct GatewayEntryMachineTests {
  private static let studioID = GatewayID(rawValue: "gw-studio")!
  private static let otherID = GatewayID(rawValue: "gw-other")!

  @Test func staleMountEventsAreIgnored() {
    var state = GatewayEntryState(phase: .connecting, mount: 2)

    let staleConnected = GatewayEntryMachine.step(
      state, .connected(mount: 1, gatewayID: Self.studioID))
    #expect(staleConnected.state == state)
    #expect(staleConnected.effects.isEmpty)

    let staleAway = GatewayEntryMachine.step(state, .away(mount: 1))
    #expect(staleAway.state == state)
    #expect(staleAway.effects.isEmpty)

    let staleRevoked = GatewayEntryMachine.step(state, .revoked(mount: 1))
    #expect(staleRevoked.state == state)
    #expect(staleRevoked.effects.isEmpty)

    let staleLost = GatewayEntryMachine.step(state, .lost(mount: 1, failure: .unreachable))
    #expect(staleLost.state == state)
    #expect(staleLost.effects.isEmpty)

    let staleWrong = GatewayEntryMachine.step(
      state, .wrongGateway(mount: 1, reported: Self.otherID))
    #expect(staleWrong.state == state)
    #expect(staleWrong.effects.isEmpty)

    // Current mount event applies.
    let effects = GatewayEntryMachine.reduce(&state, .connected(mount: 2, gatewayID: Self.studioID))
    #expect(effects.isEmpty)
    #expect(state.phase == .connected)
    #expect(state.connectionState == .connected)
    #expect(state.again == true)
    #expect(state.gatewayID == Self.studioID)
  }

  @Test func awayLeadsToAsleepWithBackoffScheduleAcrossRealEventsAndResetsOnReconnect() {
    var state = GatewayEntryState(phase: .idle, mount: 0)

    // Initial dial via real .demand(.live) -> mount 1.
    let mount1 = GatewayEntryMachine.reduce(&state, .demand(.live))
    #expect(mount1 == [.mount(version: 1)])
    #expect(state.phase == .connecting)
    #expect(state.mount == 1)

    // 1st away -> 30 s
    let first = GatewayEntryMachine.reduce(&state, .away(mount: 1, atMs: 1_000))
    #expect(state.phase == .asleep)
    #expect(state.connectionState == .asleep)
    #expect(state.probeBackoff == 1)
    #expect(state.asleepSinceMs == 1_000)
    #expect(first == [.closeMount, .probe(after: .seconds(30), token: 1)])

    // Probe timer fires via real .probeDue -> marks probe due; policy .live remounts and keeps backoff!
    let probeDue1 = GatewayEntryMachine.reduce(&state, .probeDue(token: 1))
    #expect(probeDue1.isEmpty)
    #expect(state.isProbeDue == true)
    let probeMount2 = GatewayEntryMachine.reduce(&state, .demand(.live))
    #expect(probeMount2 == [.mount(version: 2)])
    #expect(state.phase == .connecting)
    #expect(state.mount == 2)
    #expect(state.probeBackoff == 1)
    #expect(state.isProbeDue == false)

    // 2nd away via lost(.away) -> 2 min
    let second = GatewayEntryMachine.reduce(&state, .lost(mount: 2, failure: .away, atMs: 31_000))
    #expect(state.phase == .asleep)
    #expect(state.probeBackoff == 2)
    #expect(state.asleepSinceMs == 31_000)
    #expect(second == [.closeMount, .probe(after: .seconds(120), token: 2)])

    // A .live demand while asleep does nothing until the probe is due.
    #expect(GatewayEntryMachine.reduce(&state, .demand(.live)).isEmpty)
    #expect(state.phase == .asleep)

    // Remounting via the due probe preserves backoff (does not wipe it to 0).
    _ = GatewayEntryMachine.reduce(&state, .probeDue(token: 2))
    let probeMount3 = GatewayEntryMachine.reduce(&state, .demand(.live))
    #expect(probeMount3 == [.mount(version: 3)])
    #expect(state.probeBackoff == 2)

    // 3rd away -> 10 min, probeBackoff clamped to cap index (2)
    let third = GatewayEntryMachine.reduce(&state, .away(mount: 3, atMs: 151_000))
    #expect(state.phase == .asleep)
    #expect(state.probeBackoff == 2)
    #expect(third == [.closeMount, .probe(after: .seconds(600), token: 3)])

    // 4th probe -> away stays clamped at 10 min
    _ = GatewayEntryMachine.reduce(&state, .probeDue(token: 3))
    let probeMount4 = GatewayEntryMachine.reduce(&state, .demand(.live))
    #expect(probeMount4 == [.mount(version: 4)])
    let fourth = GatewayEntryMachine.reduce(&state, .away(mount: 4, atMs: 751_000))
    #expect(fourth == [.closeMount, .probe(after: .seconds(600), token: 4)])
    #expect(state.probeBackoff == 2)

    // Explicit pressReconnect resets backoff and bumps mount.
    let reconnect = GatewayEntryMachine.reduce(&state, .pressReconnect)
    #expect(state.phase == .connecting)
    #expect(state.mount == 5)
    #expect(state.probeBackoff == 0)
    #expect(state.asleepSinceMs == nil)
    #expect(reconnect == [.mount(version: 5)])
  }

  @Test func probeBackoffResetsOnlyOnConnectForegroundOrNewerDirectorySighting() {
    // 1. Successful connect resets backoff.
    var connectState = GatewayEntryState(phase: .idle, mount: 0)
    _ = GatewayEntryMachine.reduce(&connectState, .demand(.live))
    _ = GatewayEntryMachine.reduce(&connectState, .away(mount: 1, atMs: 1_000))
    _ = GatewayEntryMachine.reduce(&connectState, .probeDue(token: 1))
    _ = GatewayEntryMachine.reduce(&connectState, .demand(.live))
    #expect(connectState.probeBackoff == 1)
    _ = GatewayEntryMachine.reduce(&connectState, .connected(mount: 2, gatewayID: Self.studioID))
    #expect(connectState.probeBackoff == 0)
    #expect(connectState.asleepSinceMs == nil)

    // 2. Foreground resets backoff and moves asleep -> idle for policy scheduling.
    var fgState = GatewayEntryState(phase: .idle, mount: 0)
    _ = GatewayEntryMachine.reduce(&fgState, .demand(.live))
    _ = GatewayEntryMachine.reduce(&fgState, .away(mount: 1, atMs: 1_000))
    #expect(fgState.probeBackoff == 1)
    let fgEffects = GatewayEntryMachine.reduce(&fgState, .foreground)
    #expect(fgEffects.isEmpty)
    #expect(fgState.probeBackoff == 0)
    #expect(fgState.asleepSinceMs == nil)
    #expect(fgState.phase == .idle)

    // 3. Directory sighting older than or equal to away does NOT reset backoff.
    var dirState = GatewayEntryState(phase: .idle, mount: 0)
    _ = GatewayEntryMachine.reduce(&dirState, .demand(.live))
    _ = GatewayEntryMachine.reduce(&dirState, .away(mount: 1, atMs: 5_000))
    _ = GatewayEntryMachine.reduce(&dirState, .directorySighting(updatedAtMs: 4_000))
    #expect(dirState.probeBackoff == 1)
    #expect(dirState.phase == .asleep)
    _ = GatewayEntryMachine.reduce(&dirState, .directorySighting(updatedAtMs: 5_000))
    #expect(dirState.probeBackoff == 1)
    #expect(dirState.phase == .asleep)

    // 4. Directory sighting strictly newer than away resets backoff and wakes asleep -> idle.
    _ = GatewayEntryMachine.reduce(&dirState, .directorySighting(updatedAtMs: 5_001))
    #expect(dirState.probeBackoff == 0)
    #expect(dirState.asleepSinceMs == nil)
    #expect(dirState.phase == .idle)
  }

  @Test func applyDemandProbeIsIdempotentWhileAsleep() {
    var state = GatewayEntryState(phase: .idle, mount: 0)

    let first = GatewayEntryMachine.reduce(&state, .demand(.probe(after: .seconds(30))))
    #expect(state.phase == .asleep)
    #expect(first == [.probe(after: .seconds(30), token: 1)])

    // Repeated decide with the same probe delay must not re-emit .probe.
    let repeatSame = GatewayEntryMachine.reduce(&state, .demand(.probe(after: .seconds(30))))
    #expect(repeatSame.isEmpty)

    // Repeated decide with a longer delay must not clobber the already-scheduled earlier probe.
    let repeatLonger = GatewayEntryMachine.reduce(&state, .demand(.probe(after: .seconds(120))))
    #expect(repeatLonger.isEmpty)

    // A shorter delay (e.g. after reset) updates and emits once, then is idempotent again.
    let shorter = GatewayEntryMachine.reduce(&state, .demand(.probe(after: .seconds(15))))
    #expect(shorter == [.probe(after: .seconds(15), token: 2)])
    let repeatShorter = GatewayEntryMachine.reduce(&state, .demand(.probe(after: .seconds(15))))
    #expect(repeatShorter.isEmpty)
  }

  @Test func awayWithoutTimestampPreservesAsleepSinceMsAndBlocksOldDirectorySightings() {
    var state = GatewayEntryState(phase: .idle, mount: 0)
    _ = GatewayEntryMachine.reduce(&state, .demand(.live))
    _ = GatewayEntryMachine.reduce(&state, .away(mount: 1, atMs: 5_000))
    #expect(state.asleepSinceMs == 5_000)

    // Probe fires and next .away omits atMs -> asleepSinceMs must stay 5_000, not become nil.
    _ = GatewayEntryMachine.reduce(&state, .probeDue(token: 1))
    _ = GatewayEntryMachine.reduce(&state, .demand(.live))
    _ = GatewayEntryMachine.reduce(&state, .away(mount: 2, atMs: nil))
    #expect(state.asleepSinceMs == 5_000)

    // Same for .lost(.away, atMs: nil).
    _ = GatewayEntryMachine.reduce(&state, .probeDue(token: 2))
    _ = GatewayEntryMachine.reduce(&state, .demand(.live))
    _ = GatewayEntryMachine.reduce(&state, .lost(mount: 3, failure: .away, atMs: nil))
    #expect(state.asleepSinceMs == 5_000)

    // An older directory sighting must still be ignored (no B3 wake loop).
    _ = GatewayEntryMachine.reduce(&state, .directorySighting(updatedAtMs: 4_000))
    #expect(state.phase == .asleep)
    #expect(state.probeBackoff == 2)
    #expect(state.asleepSinceMs == 5_000)
  }

  @Test func supersededProbeDueTokensAreIgnored() {
    // 1. Shorter .demand(.probe) supersedes token 1 with token 2.
    var state = GatewayEntryState(phase: .idle, mount: 0)
    let first = GatewayEntryMachine.reduce(&state, .demand(.probe(after: .seconds(120))))
    #expect(first == [.probe(after: .seconds(120), token: 1)])

    let shorter = GatewayEntryMachine.reduce(&state, .demand(.probe(after: .seconds(30))))
    #expect(shorter == [.probe(after: .seconds(30), token: 2)])

    // Superseded token 1 firing late must be ignored.
    let staleStep = GatewayEntryMachine.step(state, .probeDue(token: 1))
    #expect(staleStep.state == state)
    #expect(staleStep.effects.isEmpty)

    // Active token 2 fires, marks probe due, and policy .live remounts.
    let dueEffects = GatewayEntryMachine.reduce(&state, .probeDue(token: 2))
    #expect(dueEffects.isEmpty)
    #expect(state.isProbeDue == true)
    let activeEffects = GatewayEntryMachine.reduce(&state, .demand(.live))
    #expect(activeEffects == [.mount(version: 1)])
    #expect(state.phase == .connecting)
    #expect(state.isProbeDue == false)

    // 2. After away schedules token 3 (120s since initial .probe bumped backoff to 1),
    // foreground -> new probe schedules token 4; token 3 is ignored.
    let awayEffects = GatewayEntryMachine.reduce(&state, .away(mount: 1, atMs: 10_000))
    #expect(awayEffects == [.closeMount, .probe(after: .seconds(120), token: 3)])

    _ = GatewayEntryMachine.reduce(&state, .foreground)
    let reProbe = GatewayEntryMachine.reduce(&state, .demand(.probe(after: .seconds(30))))
    #expect(reProbe == [.probe(after: .seconds(30), token: 4)])

    let lateToken3 = GatewayEntryMachine.step(state, .probeDue(token: 3))
    #expect(lateToken3.state == state)
    #expect(lateToken3.effects.isEmpty)
  }

  @Test func refusedIsFinalUntilRemoved() {
    var state = GatewayEntryState(phase: .connecting, mount: 1)

    let revokedEffects = GatewayEntryMachine.reduce(&state, .revoked(mount: 1))
    #expect(state.phase == .refused)
    #expect(state.connectionState == .refused)
    #expect(revokedEffects == [.closeMount])

    // Reconnect is refused.
    let reconnectStep = GatewayEntryMachine.step(state, .pressReconnect)
    #expect(reconnectStep.state == state)
    #expect(reconnectStep.effects.isEmpty)
    #expect(reconnectStep.refused == .refused)

    // Policy demands do not move a refused entry.
    for demand in [GatewayDemand.live, .idle, .probe(after: .seconds(30))] {
      let step = GatewayEntryMachine.step(state, .demand(demand))
      #expect(step.state == state)
      #expect(step.effects.isEmpty)
    }

    // Mount events do not move a refused entry.
    let connectStep = GatewayEntryMachine.step(
      state, .connected(mount: 1, gatewayID: Self.studioID))
    #expect(connectStep.state == state)
    #expect(connectStep.effects.isEmpty)

    // Only pressRemove transitions it to .removed.
    let removeEffects = GatewayEntryMachine.reduce(&state, .pressRemove)
    #expect(state.phase == .removed)
    #expect(removeEffects == [.retire, .remove])
  }

  @Test func reconnectBumpsMountAndShowsReconnectingAfterPreviousConnect() {
    var state = GatewayEntryState(phase: .idle, mount: 0)

    let startEffects = GatewayEntryMachine.reduce(&state, .demand(.live))
    #expect(state.mount == 1)
    #expect(state.connectionState == .connecting)
    #expect(startEffects == [.mount(version: 1)])

    _ = GatewayEntryMachine.reduce(&state, .identifying(mount: 1))
    #expect(state.connectionState == .identifying)

    _ = GatewayEntryMachine.reduce(&state, .connected(mount: 1, gatewayID: Self.studioID))
    #expect(state.connectionState == .connected)

    let reconnectEffects = GatewayEntryMachine.reduce(&state, .pressReconnect)
    #expect(state.mount == 2)
    #expect(state.connectionState == .reconnecting)
    #expect(reconnectEffects == [.mount(version: 2)])
  }

  @Test func wrongGatewayClosesMountAndEntersIdentityChangedWithPlainLanguageDetail() {
    var state = GatewayEntryState(phase: .identifying, mount: 3, gatewayID: Self.studioID)

    let effects = GatewayEntryMachine.reduce(
      &state, .wrongGateway(mount: 3, reported: Self.otherID))
    #expect(state.phase == .identityChanged)
    #expect(state.connectionState == .identityChanged)
    #expect(effects == [.closeMount])
    #expect(state.detail != nil)
    #expect(state.detail?.isEmpty == false)
    #expect(state.detail?.contains(Self.otherID.rawValue) == false)

    // Policy .live does not auto-reconnect an identityChanged entry.
    let demandStep = GatewayEntryMachine.step(state, .demand(.live))
    #expect(demandStep.state == state)
    #expect(demandStep.effects.isEmpty)
  }

  @Test func removedRejectsFurtherPresses() {
    var state = GatewayEntryState(phase: .connected, mount: 2, again: true, gatewayID: Self.studioID)
    let effects = GatewayEntryMachine.reduce(&state, .pressRemove)
    #expect(state.phase == .removed)
    #expect(effects == [.closeMount, .retire, .remove])

    let reconnectStep = GatewayEntryMachine.step(state, .pressReconnect)
    #expect(reconnectStep.refused == .removed)
    #expect(reconnectStep.effects.isEmpty)

    let removeAgainStep = GatewayEntryMachine.step(state, .pressRemove)
    #expect(removeAgainStep.refused == .removed)
    #expect(removeAgainStep.effects.isEmpty)
  }
}

@Test func asleepEntryIsNotRedialledByLiveDemandsWhenAwayHasNoTimestamp() {
  var state = GatewayEntryState(phase: .connecting, mount: 1)
  _ = GatewayEntryMachine.reduce(&state, .away(mount: 1, atMs: 1_000))
  var mounts = 0
  for _ in 0..<10 {
    let effects = GatewayEntryMachine.reduce(&state, .demand(.live))
    mounts += effects.filter { if case .mount = $0 { true } else { false } }.count
    _ = GatewayEntryMachine.reduce(&state, .away(mount: state.mount, atMs: nil))
  }
  #expect(mounts == 0)
  #expect(state.phase == .asleep)
  #expect(state.scheduledProbeDelay != nil)
}

@Test func repeatedDirectorySightingWakesAndResetsOnlyOnce() {
  var state = GatewayEntryState(phase: .connecting, mount: 1)
  _ = GatewayEntryMachine.reduce(&state, .lost(mount: 1, failure: .other("down")))
  #expect(state.phase == .unreachable)
  _ = GatewayEntryMachine.reduce(&state, .directorySighting(updatedAtMs: 5_000, nowMs: 6_000))
  #expect(state.phase == .idle)
  _ = GatewayEntryMachine.reduce(&state, .demand(.live))
  _ = GatewayEntryMachine.reduce(&state, .lost(mount: state.mount, failure: .other("down")))
  #expect(state.phase == .unreachable)
  #expect(state.probeBackoff == 1)
  for _ in 0..<10 {
    _ = GatewayEntryMachine.reduce(&state, .directorySighting(updatedAtMs: 5_000, nowMs: 6_000))
  }
  #expect(state.phase == .unreachable)
  #expect(state.probeBackoff == 1)
}

@Test func staleRepeatedSightingDoesNotKeepCancellingTheProbe() {
  let now: UInt64 = 1_000 + GatewayConnectionPolicy.awakeWindowMs + 1
  var state = GatewayEntryState(phase: .connecting, mount: 1)
  _ = GatewayEntryMachine.reduce(&state, .lost(mount: 1, failure: .other("down")))
  let token = state.probeToken
  for _ in 0..<10 {
    _ = GatewayEntryMachine.reduce(&state, .directorySighting(updatedAtMs: 1_000, nowMs: now))
  }
  #expect(state.phase == .unreachable)
  #expect(state.probeToken == token)
  _ = GatewayEntryMachine.reduce(&state, .probeDue(token: token))
  #expect(GatewayEntryMachine.reduce(&state, .demand(.live)) == [.mount(version: 2)])
}
