import Foundation
import Observation

/// Reads queued items with no more than `width` in flight at once, so reading a whole
/// project's chats doesn't fan out one request per chat at the same moment. Items asked for
/// again while queued or in flight are read once. Pausing starts nothing new; what is in
/// flight finishes, and the rest waits for `resume`.
@MainActor
@Observable
final class BoundedReadQueue<ID: Hashable & Sendable> {
  private let width: Int
  @ObservationIgnored private let read: @MainActor (ID) async -> Void
  private(set) var queued: [ID] = []
  private(set) var inFlight: Set<ID> = []
  private(set) var paused = false

  init(width: Int, read: @escaping @MainActor (ID) async -> Void) {
    self.width = max(1, width)
    self.read = read
  }

  /// Something is queued or being read.
  var busy: Bool { !queued.isEmpty || !inFlight.isEmpty }

  func enqueue(_ ids: [ID]) {
    for id in ids where !inFlight.contains(id) && !queued.contains(id) { queued.append(id) }
    pump()
  }

  func pause() { paused = true }

  func resume() {
    paused = false
    pump()
  }

  private func pump() {
    while !paused, inFlight.count < width, !queued.isEmpty {
      let id = queued.removeFirst()
      inFlight.insert(id)
      let read = read
      Task { [weak self] in
        await read(id)
        self?.finish(id)
      }
    }
  }

  private func finish(_ id: ID) {
    inFlight.remove(id)
    pump()
  }
}
