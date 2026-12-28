import Foundation

actor SampleHandoffs: HandoffsGateway {
  private var held = [
    Handoff(
      id: "hand-1", offered: true, side: .received, stage: .asked, person: "mira",
      title: "Dark colors for charts", bytes: 2_400_000, atMs: sampleTime(minutesAgo: 5)),
    Handoff(
      id: "hand-2", offered: true, side: .received, stage: .asked, person: "jon",
      title: "Keyboard moves between panes", bytes: 860_000, atMs: sampleTime(minutesAgo: 60)),
    Handoff(
      id: "hand-3", side: .given, stage: .theirs, person: "mira",
      title: "Fix release signing on CI", chat: SampleHandoffs.chat,
      atMs: sampleTime(minutesAgo: 120)),
  ]
  /// A chat of the development fixture, in its first project.
  private static let chat = "00000000-0000-4000-8000-000000000002"
  private var watchers: [UUID: AsyncStream<Void>.Continuation] = [:]

  func handoffs() -> HandoffList { HandoffList(items: held) }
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
    tell()
  }
  private func tell() { for watcher in watchers.values { watcher.yield() } }
  /// Takes a moment, as opening a chat does.
  func accept(_ id: String, into project: String?) async throws -> HandoffOutcome {
    try await Task.sleep(for: .seconds(1))
    drop { $0.id == id }
    return HandoffOutcome(chat: Self.chat)
  }
  func decline(_ id: String) -> HandoffOutcome {
    drop { $0.id == id }
    return HandoffOutcome()
  }
  func start(chat: String, to person: String) -> HandoffOutcome {
    held.append(
      Handoff(id: chat, side: .given, stage: .asked, person: person, chat: chat))
    tell()
    return HandoffOutcome()
  }
  func end(chat: String, by wish: HandoffWish) -> HandoffOutcome {
    drop { $0.chat == chat }
    return HandoffOutcome()
  }
}
