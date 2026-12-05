import Foundation
import Testing

@testable import NessaFeatures

/// Every sequence of up to five route events, run against a session that
/// does what the effects say, keeps the route's promises.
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

  private static func run(_ sequence: [Step]) -> String? {
    var state = RouteState()
    var session = Session()
    for (index, step) in sequence.enumerated() {
      let event: RouteEvent
      switch step {
      case .lost:
        session.on = nil
        continue
      case .enter(let way, let explicit, let automatic):
        event = .enter(
          way, explicit: explicit, automatic: automatic, live: session.on == state.taken)
      case .forgetBegan(let way):
        guard !session.began.contains(where: { $0.names(way) }) else { continue }
        session.began.append(way)
        event = .forgetBegan(way)
      case .forgetEnded(let way):
        guard let at = session.began.firstIndex(where: { $0.names(way) }) else { continue }
        session.began.remove(at: at)
        event = .forgetEnded(way)
      }
      let before = state
      let effects = RouteMachine.reduce(&state, event)
      if let way = effects.dropOnly, session.on?.names(way) == true { session.on = nil }
      if effects.dropAll, session.on != .saved { session.on = nil }
      if let way = effects.connect {
        if let on = session.on, on != .saved, on != way {
          return "step \(index): connected \(way) while still holding \(on)"
        }
        if state.leaving.contains(where: { $0.names(way) }) {
          return "step \(index): connected \(way) while it is being forgotten"
        }
        session.on = way
      }
      if let on = session.on, state.leaving.contains(where: { $0.names(on) }) {
        return "step \(index): the session is on \(on) while it is being forgotten"
      }
      if case .enter(let way, let explicit, let automatic, _) = event {
        let forgotten = before.leaving.contains(where: { $0.names(way) })
        if effects.connect != nil, way != .saved, !explicit, !automatic {
          return "step \(index): \(way) connected after Disconnect without the person asking"
        }
        if explicit, !forgotten, session.on != way {
          return "step \(index): the person asked for \(way) and the session is not on it"
        }
        if forgotten, state.taken == way {
          return "step \(index): \(way) taken while it is being forgotten"
        }
      }
      if state.leaving.count != session.began.count {
        return "step \(index): leaving \(state.leaving) does not match \(session.began)"
      }
    }
    return nil
  }

  @Test func everySequenceOfUpToFiveEventsKeepsTheRoutesPromises() {
    var sequences: [[Step]] = [[]]
    var checked = 0
    for _ in 0..<5 {
      sequences = sequences.flatMap { prefix in Self.steps.map { prefix + [$0] } }
      for sequence in sequences {
        checked += 1
        if let broken = Self.run(sequence) {
          Issue.record("\(broken)\n\(sequence.map(\.description).joined(separator: "\n"))")
          return
        }
      }
    }
    #expect(checked > 100_000)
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
}
