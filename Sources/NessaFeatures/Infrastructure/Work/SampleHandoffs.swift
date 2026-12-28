import Foundation

actor SampleHandoffs: HandoffsGateway {
  private var held = [
    Handoff(
      id: "hand-1", offered: true, side: .received, stage: .asked, person: "mira",
      title: "Dark colors for charts", bytes: 2_400_000, atMs: sampleTime(minutesAgo: 5)),
    Handoff(
      id: "hand-2", side: .given, stage: .theirs, person: "mira",
      title: "Fix release signing on CI", atMs: sampleTime(minutesAgo: 120)),
  ]
  private var watchers: [UUID: AsyncStream<Void>.Continuation] = [:]

  func handoffs() -> [Handoff] { held }
  func changes() -> AsyncStream<Void> {
    let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let id = UUID()
    watchers[id] = continuation
    continuation.onTermination = { _ in Task { await self.leave(id) } }
    return stream
  }
  private func leave(_ id: UUID) { watchers[id] = nil }
  private func drop(_ matches: (Handoff) -> Bool) {
    held.removeAll(where: matches)
    for watcher in watchers.values { watcher.yield() }
  }
  func accept(_ id: String, into project: String?) { drop { $0.id == id } }
  func decline(_ id: String) { drop { $0.id == id } }
  func start(chat: String, to person: String) {}
  func end(chat: String, by wish: HandoffWish) { drop { $0.chat == chat } }
}
