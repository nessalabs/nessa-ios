import Foundation
import Testing

@testable import NessaFeatures

/// Every route a session can reach, run against a session that does what
/// the effects say, keeps the route's promises.
@Suite struct RouteMachineTests {
  private static let organization = WayIn.organization(
    HostedOrganization(origin: "https://nessa.example.com"))
  private static let desktop = WayIn.desktop(
    LinkedDesktop(
      id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "Studio",
      gateway: "gateway", address: "192.0.2.4:7777", receiver: "receiver", linkedAtMs: 1))
  private static let ways: [WayIn] = [organization, desktop, .saved]

  private enum Step: CustomStringConvertible {
    case enter(WayIn, explicit: Bool, automatic: Bool)
    case forgetBegan(WayIn)
    case forgetEnded(WayIn)
    /// The session's connection failed or dropped on its own.
    case lost
    var description: String {
      switch self {
      case .enter(let way, let explicit, let automatic):
        return "enter(\(way), explicit: \(explicit), automatic: \(automatic))"
      case .forgetBegan(let way): return "forgetBegan(\(way))"
      case .forgetEnded(let way): return "forgetEnded(\(way))"
      case .lost: return "lost"
      }
    }
  }

  private static let steps: [Step] = {
    var steps: [Step] = []
    for way in ways {
      for explicit in [false, true] {
        for automatic in [false, true] {
          steps.append(.enter(way, explicit: explicit, automatic: automatic))
        }
      }
    }
    for way in [organization, desktop] {
      steps.append(.forgetBegan(way))
      steps.append(.forgetEnded(way))
    }
    steps.append(.lost)
    return steps
  }()

  /// The session the effects drive: the route it is on, if any.
  private struct Session {
    var on: WayIn?
    var began: [WayIn] = []
  }

  /// The route state and the session it drives: what one step starts from.
  private struct World {
    var state = RouteState()
    var session = Session()
    /// Two worlds with the same key behave the same from here on.
    var key: String { "\(state) \(String(describing: session.on)) \(session.began)" }
  }

  /// Takes one step from `world`, or says which promise it broke.
  private static func advance(_ world: inout World, _ step: Step) -> String? {
    var state = world.state
    var session = world.session
    defer { world = World(state: state, session: session) }
    let event: RouteEvent
    switch step {
    case .lost:
      session.on = nil
      return nil
    case .enter(let way, let explicit, let automatic):
      event = .enter(
        way, explicit: explicit, automatic: automatic, live: session.on == state.taken)
    case .forgetBegan(let way):
      guard !session.began.contains(where: { $0.names(way) }) else { return nil }
      session.began.append(way)
      event = .forgetBegan(way)
    case .forgetEnded(let way):
      guard let at = session.began.firstIndex(where: { $0.names(way) }) else { return nil }
      session.began.remove(at: at)
      event = .forgetEnded(way)
    }
    let before = state
    let effects = RouteMachine.reduce(&state, event)
    if let way = effects.dropOnly, session.on?.names(way) == true { session.on = nil }
    if effects.dropAll, session.on != .saved { session.on = nil }
    if let way = effects.connect {
      if let on = session.on, on != .saved, on != way {
        return "connected \(way) while still holding \(on)"
      }
      if state.leaving.contains(where: { $0.names(way) }) {
        return "connected \(way) while it is being forgotten"
      }
      session.on = way
    }
    if let on = session.on, state.leaving.contains(where: { $0.names(on) }) {
      return "the session is on \(on) while it is being forgotten"
    }
    if case .enter(let way, let explicit, let automatic, _) = event {
      let forgotten = before.leaving.contains(where: { $0.names(way) })
      if effects.connect != nil, way != .saved, !explicit, !automatic {
        return "\(way) connected after Disconnect without the person asking"
      }
      if explicit, !forgotten, session.on != way {
        return "the person asked for \(way) and the session is not on it"
      }
      if forgotten, state.taken == way {
        return "\(way) taken while it is being forgotten"
      }
    }
    if state.leaving.count != session.began.count {
      return "leaving \(state.leaving) does not match \(session.began)"
    }
    return nil
  }

  /// Walks every world reachable from the start, by any sequence of steps of
  /// any length, and takes every step from each: a broken promise anywhere
  /// is found, with the shortest sequence that reaches it.
  @Test func everyReachableRouteKeepsTheRoutesPromises() {
    var seen: Set<String> = [World().key]
    var frontier: [(world: World, path: [Step])] = [(World(), [])]
    while !frontier.isEmpty {
      var next: [(world: World, path: [Step])] = []
      for (world, path) in frontier {
        for step in Self.steps {
          var after = world
          if let broken = Self.advance(&after, step) {
            let trace = (path + [step]).map(\.description).joined(separator: "\n")
            Issue.record("\(broken)\n\(trace)")
            return
          }
          if seen.insert(after.key).inserted { next.append((after, path + [step])) }
        }
      }
      frontier = next
    }
    #expect(seen.count > 20)
  }

  @Test func aForgottenWayIsTakenAgainOnceItsRemovalSettles() {
    var state = RouteState()
    _ = RouteMachine.reduce(&state, .enter(Self.desktop, explicit: false, automatic: true, live: false))
    _ = RouteMachine.reduce(&state, .forgetBegan(Self.desktop))
    #expect(
      RouteMachine.reduce(&state, .enter(Self.desktop, explicit: true, automatic: true, live: false))
        == RouteEffects())
    _ = RouteMachine.reduce(&state, .forgetEnded(Self.desktop))
    #expect(
      RouteMachine.reduce(&state, .enter(Self.desktop, explicit: false, automatic: true, live: false))
        .connect == Self.desktop)
  }

  @Test func reEnteringSameDesktopAfterBindingGatewayIDDoesNotDropOrReconnect() {
    var state = RouteState()
    let initial = LinkedDesktop(
      id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "Studio",
      gateway: "gateway", address: "192.0.2.4:7777", receiver: "receiver", linkedAtMs: 1)
    let bound = initial.binding(gatewayID: "gw-studio")

    let first = RouteMachine.reduce(
      &state, .enter(.desktop(initial), explicit: false, automatic: true, live: false))
    #expect(first.connect == .desktop(initial))

    let afterBindAuto = RouteMachine.reduce(
      &state, .enter(.desktop(bound), explicit: false, automatic: true, live: true))
    #expect(afterBindAuto == RouteEffects())

    let afterBindExplicit = RouteMachine.reduce(
      &state, .enter(.desktop(bound), explicit: true, automatic: true, live: true))
    #expect(afterBindExplicit == RouteEffects())
  }
}
