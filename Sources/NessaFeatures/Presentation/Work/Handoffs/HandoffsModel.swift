import Foundation
import Observation

/// The handoffs of one computer, kept up to date while a screen shows them.
@MainActor @Observable final class HandoffsModel {
  private(set) var list: Loaded<HandoffList> = .loading
  @ObservationIgnored private var turn = 0

  /// Reads, then reads again whenever the computer says something changed. The computer hears of
  /// the other person's side only by asking, so while something is under way it is also asked
  /// from time to time. Ends when its task does.
  func follow(_ port: (any HandoffsGateway)?) async {
    guard let port else { return list = .failed(WorkCopy.notOffered) }
    let changes = await port.changes()
    await read(port)
    await withTaskGroup(of: Void.self) { group in
      group.addTask { for await _ in changes { await self.read(port) } }
      group.addTask {
        while !Task.isCancelled {
          do { try await Task.sleep(for: await self.pace) } catch { return }
          await self.read(port)
        }
      }
    }
  }

  func read(_ port: (any HandoffsGateway)?) async {
    turn += 1
    let mine = turn
    do {
      guard let port else { throw WorkRefusal.notOffered }
      let read = try await port.handoffs()
      if mine == turn, !Task.isCancelled, list.value != read { list = .ready(read) }
    } catch {
      guard mine == turn, !Task.isCancelled, list.value == nil else { return }
      list = .failed(WorkCopy.reason(error))
    }
  }

  private var pace: Duration { Self.pace(list.value?.items ?? []) }
  /// The desktop's own pace.
  nonisolated static func pace(_ items: [Handoff]) -> Duration {
    if items.contains(where: { $0.stage == .arriving || ($0.stage == .returning && !$0.stuck) }) {
      return .seconds(2)
    }
    return items.contains { $0.side == .given && ($0.stage == .asked || $0.stage == .theirs) }
      ? .seconds(10) : .seconds(60)
  }
}
