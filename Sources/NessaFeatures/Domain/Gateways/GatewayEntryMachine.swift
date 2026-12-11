import Foundation

/// The internal lifecycle phase of one gateway entry's reducer.
public enum GatewayEntryPhase: Equatable, Hashable, Sendable {
  case idle
  case connecting
  case identifying
  case connected
  case asleep
  case unreachable
  case refused
  case identityChanged
  case removed
}

/// State owned by `GatewayEntryMachine` for a single gateway entry.
public struct GatewayEntryState: Equatable, Sendable {
  public var phase: GatewayEntryPhase
  /// The current mount's version. Only events carrying this mount version apply.
  public var mount: Int
  /// Whether this entry had connected before (displays `.connecting` as `.reconnecting`).
  public var again: Bool
  /// Plain-language detail associated with the current phase.
  public var detail: String?
  /// Consecutive away/probe backoff step; preserved across probe→remount→away cycles
  /// and reset only on connect, foreground, explicit reconnect, or a fresher directory sighting.
  public var probeBackoff: Int
  /// When this entry entered `.asleep` from an away event (server/relay epoch ms), if known.
  ///
  /// Must be on the same server/relay clock as `.directorySighting(updatedAtMs:)` so stale
  /// sightings are never mistaken for fresh wakeups due to device wall-clock skew.
  public var asleepSinceMs: UInt64?
  /// Currently scheduled probe delay while `.asleep`, used to keep `.demand(.probe)` idempotent.
  public var scheduledProbeDelay: Duration?
  /// Monotonically increasing generation tag for scheduled probes; only `.probeDue(token:)`
  /// matching this token while `.asleep` or `.unreachable` marks the probe due.
  public var probeToken: Int
  /// Whether a scheduled probe timer has fired and this entry is awaiting a dial slot
  /// from `GatewayConnectionPolicy` (subject to `maxConcurrentConnecting`).
  public var isProbeDue: Bool
  /// The newest directory sighting this entry has seen (server/relay epoch ms). A sighting
  /// only wakes the entry or resets backoff once: repeats and older ones are ignored.
  public var lastSightingMs: UInt64?
  /// The gateway identity last confirmed on this entry, if any.
  public var gatewayID: GatewayID?

  public init(
    phase: GatewayEntryPhase = .idle,
    mount: Int = 0,
    again: Bool = false,
    detail: String? = nil,
    probeBackoff: Int = 0,
    asleepSinceMs: UInt64? = nil,
    scheduledProbeDelay: Duration? = nil,
    probeToken: Int = 0,
    isProbeDue: Bool = false,
    lastSightingMs: UInt64? = nil,
    gatewayID: GatewayID? = nil
  ) {
    self.phase = phase
    self.mount = mount
    self.again = again
    self.detail = detail
    self.probeBackoff = probeBackoff
    self.asleepSinceMs = asleepSinceMs
    self.scheduledProbeDelay = scheduledProbeDelay
    self.probeToken = probeToken
    self.isProbeDue = isProbeDue
    self.lastSightingMs = lastSightingMs
    self.gatewayID = gatewayID
  }

  /// The connection state exposed in `GatewaySnapshot`.
  public var connectionState: GatewayConnectionState {
    switch phase {
    case .idle, .removed:
      return .idle
    case .connecting:
      return again ? .reconnecting : .connecting
    case .identifying:
      return .identifying
    case .connected:
      return .connected
    case .asleep:
      return .asleep
    case .unreachable:
      return .unreachable
    case .refused:
      return .refused
    case .identityChanged:
      return .identityChanged
    }
  }
}

/// Events accepted by `GatewayEntryMachine`.
public enum GatewayEntryEvent: Equatable, Sendable {
  /// The mount reached the transport and is verifying the gateway identity.
  case identifying(mount: Int)
  /// The mount authenticated and reported `gatewayID`.
  case connected(mount: Int, gatewayID: GatewayID)
  /// The mount lost its connection or failed to connect.
  /// When `failure` is `.away`, `atMs` (server/relay epoch ms, same clock as directory
  /// `updatedAtMs`) records when the gateway went asleep; if `nil`, any previously recorded
  /// `asleepSinceMs` is preserved.
  case lost(mount: Int, failure: DesktopLinkFailure, atMs: UInt64? = nil)
  /// The relay reported that the gateway is away/asleep.
  /// `atMs` must be on the same server/relay clock (epoch ms) as directory `updatedAtMs`;
  /// if `nil`, any previously recorded `asleepSinceMs` is preserved.
  case away(mount: Int, atMs: UInt64? = nil)
  /// Access was revoked or denied by the gateway.
  case revoked(mount: Int)
  /// The pinned endpoint reported a different `GatewayID` than expected.
  case wrongGateway(mount: Int, reported: GatewayID)
  /// A new demand from `GatewayConnectionPolicy`.
  case demand(GatewayDemand)
  /// A scheduled wake/reachability probe timer fired while asleep or unreachable.
  /// Only applies when `token` matches the currently active `state.probeToken`.
  /// Marks `state.isProbeDue = true` so `GatewayConnectionPolicy.decide` can grant a dial slot
  /// subject to `maxConcurrentConnecting` (or defer it while over cap).
  case probeDue(token: Int)
  /// The app returned to the foreground; resets probe backoff.
  case foreground
  /// The account directory reported a sighting timestamp (server/relay epoch ms, same clock
  /// as `asleepSinceMs`) for this entry. Wakes the entry and resets probe backoff only when
  /// the sighting is strictly newer than both the last sighting seen and the last away
  /// timestamp, and, when `nowMs` is given, within `GatewayConnectionPolicy.awakeWindowMs`.
  /// This is the only way a directory refresh wakes an asleep or unreachable entry, so the
  /// application layer must deliver it whenever the directory is refreshed.
  case directorySighting(updatedAtMs: UInt64, nowMs: UInt64? = nil)
  /// The user explicitly asked to reconnect this entry.
  case pressReconnect
  /// The user explicitly asked to forget/remove this entry.
  case pressRemove
}

/// Side effects returned by `GatewayEntryMachine` for the application layer to execute.
public enum GatewayEntryEffect: Equatable, Sendable {
  /// Close any previous mount and start a new mount tagged with `version`.
  case mount(version: Int)
  /// Close the current mount without starting a new one.
  case closeMount
  /// Schedule a wake/reachability probe after the given duration, tagged with `token`
  /// to pass back in `.probeDue(token:)`.
  case probe(after: Duration, token: Int)
  /// Drain and retire this entry's local credentials/directory.
  case retire
  /// Remove this entry from the registry.
  case remove
}

/// Why a user action was not taken by the reducer.
public enum GatewayEntryRefusal: Equatable, Sendable {
  case refused
  case removed
}

/// Result of one pure reducer step.
public struct GatewayEntryStep: Equatable, Sendable {
  public let state: GatewayEntryState
  public let effects: [GatewayEntryEffect]
  public let refused: GatewayEntryRefusal?

  public init(
    state: GatewayEntryState,
    effects: [GatewayEntryEffect] = [],
    refused: GatewayEntryRefusal? = nil
  ) {
    self.state = state
    self.effects = effects
    self.refused = refused
  }
}

/// Pure reducer for a single gateway entry's connection lifecycle.
///
/// Enforces two core invariants:
/// - **Stale-mount fence**: connection events only apply when their `mount`
///   matches `state.mount` and the entry is in an active mount phase.
/// - **Final refusal**: once `.refused`, no connection event, policy demand, or
///   reconnect press moves the entry; only removing it (or re-pairing as a new
///   entry) ends it.
///
/// Infrastructure and application-layer contracts:
/// - **Dial timeouts**: the domain has no dial timeout; the infrastructure layer must
///   deliver `.lost(mount:failure:atMs:)` if a dial attempt times out so the entry
///   releases its concurrent dial slot and enters probe backoff.
/// - **Probe timer lifecycle**: if an entry's `GatewayEntryState` is ever recreated
///   from scratch, the application layer must cancel any pending probe timers for the
///   replaced state so stale `.probeDue(token:)` events cannot collide with fresh tokens.
public enum GatewayEntryMachine {
  /// Backoff schedule for probing asleep or unreachable gateways: 30 s, 2 min, then every 10 min.
  public static let probeSchedule: [Duration] = [
    .seconds(30),
    .seconds(120),
    .seconds(600),
  ]

  public static func probeDelay(for attempt: Int) -> Duration {
    let clamped = max(0, min(attempt, probeSchedule.count - 1))
    return probeSchedule[clamped]
  }

  private static func nextProbeBackoff(after current: Int) -> Int {
    min(max(0, current) + 1, probeSchedule.count - 1)
  }

  /// Phases that own an active mount.
  private static func isTrying(_ phase: GatewayEntryPhase) -> Bool {
    switch phase {
    case .connecting, .identifying, .connected:
      return true
    case .idle, .asleep, .unreachable, .refused, .identityChanged, .removed:
      return false
    }
  }

  /// Takes one event and returns the next state and effects.
  public static func step(
    _ state: GatewayEntryState,
    _ event: GatewayEntryEvent
  ) -> GatewayEntryStep {
    if state.phase == .removed {
      switch event {
      case .pressReconnect, .pressRemove:
        return GatewayEntryStep(state: state, effects: [], refused: .removed)
      default:
        return GatewayEntryStep(state: state)
      }
    }

    switch event {
    case .identifying(let mount):
      guard mount == state.mount, state.phase == .connecting else {
        return GatewayEntryStep(state: state)
      }
      var next = state
      next.phase = .identifying
      next.detail = nil
      return GatewayEntryStep(state: next)

    case .connected(let mount, let gatewayID):
      guard mount == state.mount, isTrying(state.phase) else {
        return GatewayEntryStep(state: state)
      }
      var next = state
      next.phase = .connected
      next.again = true
      next.detail = nil
      next.probeBackoff = 0
      next.asleepSinceMs = nil
      next.scheduledProbeDelay = nil
      next.isProbeDue = false
      next.gatewayID = gatewayID
      return GatewayEntryStep(state: next)

    case .away(let mount, let atMs):
      guard mount == state.mount, isTrying(state.phase) else {
        return GatewayEntryStep(state: state)
      }
      return transitionToAsleep(state, atMs: atMs)

    case .lost(let mount, let failure, let atMs):
      guard mount == state.mount, isTrying(state.phase) else {
        return GatewayEntryStep(state: state)
      }
      switch failure {
      case .away:
        return transitionToAsleep(state, atMs: atMs)
      case .denied, .introductionRefused:
        var next = state
        next.phase = .refused
        next.detail = "Access refused"
        next.scheduledProbeDelay = nil
        next.isProbeDue = false
        return GatewayEntryStep(state: next, effects: [.closeMount])
      case .other(let detail):
        return transitionToUnreachable(state, detail: detail, atMs: atMs)
      default:
        return transitionToUnreachable(state, detail: nil, atMs: atMs)
      }

    case .revoked(let mount):
      guard mount == state.mount, isTrying(state.phase) else {
        return GatewayEntryStep(state: state)
      }
      var next = state
      next.phase = .refused
      next.detail = "Access revoked"
      next.scheduledProbeDelay = nil
      next.isProbeDue = false
      return GatewayEntryStep(state: next, effects: [.closeMount])

    case .wrongGateway(let mount, _):
      guard mount == state.mount, isTrying(state.phase) else {
        return GatewayEntryStep(state: state)
      }
      var next = state
      next.phase = .identityChanged
      next.detail = "This computer's identity changed"
      next.scheduledProbeDelay = nil
      next.isProbeDue = false
      return GatewayEntryStep(state: next, effects: [.closeMount])

    case .demand(let demand):
      return applyDemand(state, demand)

    case .probeDue(let token):
      guard state.phase == .asleep || state.phase == .unreachable,
        state.scheduledProbeDelay != nil,
        !state.isProbeDue,
        token == state.probeToken
      else {
        return GatewayEntryStep(state: state)
      }
      var next = state
      next.isProbeDue = true
      return GatewayEntryStep(state: next)

    case .foreground:
      if state.phase == .refused || state.phase == .identityChanged {
        return GatewayEntryStep(state: state)
      }
      var next = state
      next.probeBackoff = 0
      next.asleepSinceMs = nil
      next.lastSightingMs = nil
      if state.phase == .asleep || state.phase == .unreachable {
        next.phase = .idle
        next.detail = nil
        next.scheduledProbeDelay = nil
        next.isProbeDue = false
      }
      return GatewayEntryStep(state: next)

    case .directorySighting(let updatedAtMs, let nowMs):
      if state.phase == .refused || state.phase == .identityChanged {
        return GatewayEntryStep(state: state)
      }
      if let lastSightingMs = state.lastSightingMs, updatedAtMs <= lastSightingMs {
        return GatewayEntryStep(state: state)
      }
      var next = state
      next.lastSightingMs = updatedAtMs
      if let asleepSinceMs = state.asleepSinceMs, updatedAtMs <= asleepSinceMs {
        return GatewayEntryStep(state: next)
      }
      if let nowMs, nowMs > updatedAtMs, nowMs - updatedAtMs > GatewayConnectionPolicy.awakeWindowMs {
        return GatewayEntryStep(state: next)
      }
      next.probeBackoff = 0
      next.asleepSinceMs = nil
      if state.phase == .asleep || state.phase == .unreachable {
        next.phase = .idle
        next.detail = nil
        next.scheduledProbeDelay = nil
        next.isProbeDue = false
      }
      return GatewayEntryStep(state: next)

    case .pressReconnect:
      if state.phase == .refused {
        return GatewayEntryStep(state: state, effects: [], refused: .refused)
      }
      return remount(state, resetBackoff: true)

    case .pressRemove:
      var next = state
      next.phase = .removed
      next.detail = nil
      next.scheduledProbeDelay = nil
      next.isProbeDue = false
      var effects: [GatewayEntryEffect] = []
      if isTrying(state.phase) {
        effects.append(.closeMount)
      }
      effects.append(.retire)
      effects.append(.remove)
      return GatewayEntryStep(state: next, effects: effects)
    }
  }

  /// Mutating convenience wrapper around `step(_:_:)`.
  @discardableResult
  public static func reduce(
    _ state: inout GatewayEntryState,
    _ event: GatewayEntryEvent
  ) -> [GatewayEntryEffect] {
    let result = step(state, event)
    state = result.state
    return result.effects
  }

  private static func transitionToAsleep(
    _ state: GatewayEntryState,
    atMs: UInt64?
  ) -> GatewayEntryStep {
    let delay = probeDelay(for: state.probeBackoff)
    let nextProbeToken = state.probeToken + 1
    var next = state
    next.phase = .asleep
    next.detail = "Asleep"
    next.probeBackoff = nextProbeBackoff(after: state.probeBackoff)
    next.asleepSinceMs = atMs ?? state.asleepSinceMs
    next.scheduledProbeDelay = delay
    next.probeToken = nextProbeToken
    next.isProbeDue = false
    return GatewayEntryStep(
      state: next,
      effects: [.closeMount, .probe(after: delay, token: nextProbeToken)]
    )
  }

  private static func transitionToUnreachable(
    _ state: GatewayEntryState,
    detail: String?,
    atMs: UInt64?
  ) -> GatewayEntryStep {
    let delay = probeDelay(for: state.probeBackoff)
    let nextProbeToken = state.probeToken + 1
    var next = state
    next.phase = .unreachable
    next.detail = detail
    next.probeBackoff = nextProbeBackoff(after: state.probeBackoff)
    next.asleepSinceMs = atMs ?? state.asleepSinceMs
    next.scheduledProbeDelay = delay
    next.probeToken = nextProbeToken
    next.isProbeDue = false
    return GatewayEntryStep(
      state: next,
      effects: [.closeMount, .probe(after: delay, token: nextProbeToken)]
    )
  }

  private static func remount(
    _ state: GatewayEntryState,
    resetBackoff: Bool
  ) -> GatewayEntryStep {
    let nextMount = state.mount + 1
    var next = state
    next.phase = .connecting
    next.mount = nextMount
    next.again = state.again
    next.detail = nil
    next.scheduledProbeDelay = nil
    next.isProbeDue = false
    if resetBackoff {
      next.probeBackoff = 0
      next.asleepSinceMs = nil
      next.lastSightingMs = nil
    }
    return GatewayEntryStep(state: next, effects: [.mount(version: nextMount)])
  }

  private static func applyDemand(
    _ state: GatewayEntryState,
    _ demand: GatewayDemand
  ) -> GatewayEntryStep {
    // Refused is final; identityChanged requires explicit reconnect or re-binding.
    if state.phase == .refused || state.phase == .identityChanged {
      return GatewayEntryStep(state: state)
    }

    switch demand {
    case .live:
      switch state.phase {
      case .connecting, .identifying, .connected:
        return GatewayEntryStep(state: state)
      case .idle:
        return remount(state, resetBackoff: false)
      case .asleep, .unreachable:
        // Only a due probe dials a backed-off entry; a fresher directory sighting wakes it
        // to idle first through `.directorySighting`.
        guard state.isProbeDue else {
          return GatewayEntryStep(state: state)
        }
        return remount(state, resetBackoff: false)
      case .refused, .identityChanged, .removed:
        return GatewayEntryStep(state: state)
      }

    case .probe(let delay):
      if state.phase == .asleep || state.phase == .unreachable {
        if state.isProbeDue {
          // A probe is already due and deferred by the dial cap; keep it queued.
          return GatewayEntryStep(state: state)
        }
        if let scheduled = state.scheduledProbeDelay, delay >= scheduled {
          return GatewayEntryStep(state: state)
        }
        let nextProbeToken = state.probeToken + 1
        var next = state
        next.scheduledProbeDelay = delay
        next.probeToken = nextProbeToken
        return GatewayEntryStep(state: next, effects: [.probe(after: delay, token: nextProbeToken)])
      }
      let nextProbeToken = state.probeToken + 1
      var next = state
      next.phase = .asleep
      next.detail = "Asleep"
      next.probeBackoff = nextProbeBackoff(after: state.probeBackoff)
      next.scheduledProbeDelay = delay
      next.probeToken = nextProbeToken
      next.isProbeDue = false
      var effects: [GatewayEntryEffect] = []
      if isTrying(state.phase) {
        effects.append(.closeMount)
      }
      effects.append(.probe(after: delay, token: nextProbeToken))
      return GatewayEntryStep(state: next, effects: effects)

    case .idle:
      if state.phase == .idle {
        return GatewayEntryStep(state: state)
      }
      var next = state
      next.phase = .idle
      next.detail = nil
      next.scheduledProbeDelay = nil
      next.isProbeDue = false
      let effects: [GatewayEntryEffect] = isTrying(state.phase) ? [.closeMount] : []
      return GatewayEntryStep(state: next, effects: effects)
    }
  }
}
