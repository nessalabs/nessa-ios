import Foundation

/// The request ids of actions not known to be done. The same action asked again takes the same
/// id, until it succeeds or `memory` has passed: after that, the same words are something the
/// person means to do again.
struct UnfinishedRequestIDs {
  static let memory = Duration.seconds(600)
  private var held: [String: (id: String, since: ContinuousClock.Instant)] = [:]

  mutating func id(for action: String, now: ContinuousClock.Instant) -> String {
    held = held.filter { now - $0.value.since < Self.memory }
    if let known = held[action] { return known.id }
    let id = UUID().uuidString.lowercased()
    held[action] = (id, now)
    return id
  }
  mutating func succeeded(_ action: String) { held[action] = nil }
}
