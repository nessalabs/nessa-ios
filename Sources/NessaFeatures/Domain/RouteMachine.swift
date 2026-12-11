import Foundation

/// Which route the phone's session is on or moving to, and which routes are
/// being forgotten. `RouteMachine.reduce` is its only writer; the store runs
/// one event at a time and carries out the effects it returns.
public struct RouteState: Equatable, Sendable {
  public var taken: WayIn?
  public var leaving: [WayIn] = []
  public init(taken: WayIn? = nil, leaving: [WayIn] = []) {
    self.taken = taken
    self.leaving = leaving
  }
}

public enum RouteEvent: Equatable, Sendable {
  /// The phone keeps `way` as its way in. `explicit` is the person asking
  /// for it (Connect, Try again, a sign-in or pairing just made);
  /// `automatic` is automatic connection being on, which Disconnect turns
  /// off; `live` is the session connected or connecting on its route.
  case enter(WayIn, explicit: Bool, automatic: Bool, live: Bool)
  /// The record of `way` is about to be removed.
  case forgetBegan(WayIn)
  /// The removal of `way`'s record settled, whether it removed it or not.
  case forgetEnded(WayIn)
}

public struct RouteEffects: Equatable, Sendable {
  /// Let go of whatever linked route the session holds.
  public var dropAll = false
  /// Let go of what the session holds of this route only.
  public var dropOnly: WayIn?
  /// Connect this route once the drops are done.
  public var connect: WayIn?
  public init(dropAll: Bool = false, dropOnly: WayIn? = nil, connect: WayIn? = nil) {
    self.dropAll = dropAll
    self.dropOnly = dropOnly
    self.connect = connect
  }
}

public enum RouteMachine {
  public static func reduce(_ state: inout RouteState, _ event: RouteEvent) -> RouteEffects {
    switch event {
    case .enter(let way, let explicit, let automatic, let live):
      guard !state.leaving.contains(where: { $0.names(way) }) else { return .init() }
      guard explicit || automatic || way == .saved else { return .init() }
      if state.taken?.names(way) == true, live || !explicit { return .init() }
      state.taken = way
      return .init(dropAll: true, connect: way)
    case .forgetBegan(let way):
      state.leaving.append(way)
      if state.taken?.names(way) == true { state.taken = nil }
      return .init(dropOnly: way)
    case .forgetEnded(let way):
      if let index = state.leaving.firstIndex(where: { $0.names(way) }) {
        state.leaving.remove(at: index)
      }
      return .init()
    }
  }
}
