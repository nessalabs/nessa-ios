import Foundation

actor SampleTerminals: TerminalsGateway {
  private var held: [NessaTerminal] = [
    NessaTerminal(
      id: "term-1", title: "pnpm dev", command: true, chat: "sample", folder: "~/nessa-agent",
      runsOn: "MacBook Air", startedAtMs: sampleTime(minutesAgo: 12)),
    NessaTerminal(
      id: "term-2", title: "pnpm test panes", command: true, chat: "sample",
      folder: "~/nessa-agent", runsOn: "MacBook Air", startedAtMs: sampleTime(minutesAgo: 10),
      running: false, exitStatus: 0, endedAtMs: sampleTime(minutesAgo: 9)),
  ]
  private var texts: [String: [String]] = [
    "term-1": ["$ pnpm dev", "", "  VITE ready in 412 ms", "  Local: http://localhost:5173/"],
    "term-2": ["$ pnpm test panes", " 64 passed"],
  ]
  private var watchers: [UUID: AsyncStream<Void>.Continuation] = [:]

  func terminals() -> [NessaTerminal] { held }
  func changes() -> AsyncStream<Void> {
    let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let id = UUID()
    watchers[id] = continuation
    continuation.onTermination = { _ in Task { await self.leave(id) } }
    return stream
  }
  private func leave(_ id: UUID) { watchers[id] = nil }
  private func tell() { for watcher in watchers.values { watcher.yield() } }

  func open(in project: String?, command: String?) -> NessaTerminal {
    let made = NessaTerminal(
      id: "term-\(held.count + 1)", title: command ?? "zsh", command: command != nil,
      project: project, folder: "~/nessa-agent", runsOn: "MacBook Air",
      startedAtMs: sampleTime(minutesAgo: 0))
    held.insert(made, at: 0)
    texts[made.id] = [command.map { "$ \($0)" } ?? "$ "]
    tell()
    return made
  }
  func text(of id: String, from start: Int?, count: Int) -> TerminalText {
    let all = texts[id] ?? []
    let first = min(all.count, max(0, start ?? all.count - count))
    return TerminalText(
      start: first, lines: Array(all.dropFirst(first).prefix(count)), total: all.count)
  }
  func write(_ data: String, to id: String) {
    var lines = texts[id] ?? []
    if lines.isEmpty { lines = [""] }
    for (index, part) in data.replacingOccurrences(of: "\r", with: "\n")
      .split(separator: "\n", omittingEmptySubsequences: false).enumerated()
    {
      if index == 0 { lines[lines.count - 1] += part } else { lines.append("$ \(part)") }
    }
    texts[id] = lines
    tell()
  }
  func rename(_ id: String, to title: String) { tell() }
  func close(_ id: String) {
    held.removeAll { $0.id == id }
    tell()
  }
}
