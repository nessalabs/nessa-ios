import Foundation

/// Who listens to which of the gateway's events, each told every event of its name in order.
/// Owned by the socket actor.
struct GatewayEvents {
  private var listeners: [String: [UUID: AsyncStream<Data>.Continuation]] = [:]

  mutating func listen(_ name: String, _ id: UUID, _ listener: AsyncStream<Data>.Continuation) {
    listeners[name, default: [:]][id] = listener
  }
  mutating func leave(_ name: String, _ id: UUID) {
    listeners[name]?[id] = nil
    if listeners[name]?.isEmpty == true { listeners[name] = nil }
  }
  /// Whether anyone listened.
  func tell(_ name: String, payload: Data) -> Bool {
    guard let told = listeners[name] else { return false }
    for listener in told.values { listener.yield(payload) }
    return true
  }
  mutating func finishAll() {
    let all = listeners.values.flatMap(\.values)
    listeners = [:]
    for listener in all { listener.finish() }
  }
}
