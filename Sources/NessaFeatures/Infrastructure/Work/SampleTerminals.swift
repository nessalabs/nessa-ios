import Foundation

/// Terminals that answer like real ones: `pnpm dev` keeps writing, and a shell runs what is
/// typed into it far enough to try the screen.
actor SampleTerminals: TerminalsGateway {
  private var held: [NessaTerminal] = SampleTerminals.first
  private var rows: [String: [TerminalRow]] = SampleTerminals.firstRows
  private var typed: [String: String] = [:]
  private var fits: [String: TerminalFit] = [:]
  private var listeners: [UUID: AsyncStream<[NessaTerminal]>.Continuation] = [:]
  private var views:
    [UUID: (id: String, told: AsyncThrowingStream<TerminalMessage, any Error>.Continuation)] = [:]
  private var writing: Task<Void, Never>?

  func terminals() -> AsyncStream<[NessaTerminal]> {
    let (stream, continuation) = AsyncStream<[NessaTerminal]>.makeStream(
      bufferingPolicy: .bufferingNewest(1))
    let id = UUID()
    listeners[id] = continuation
    continuation.onTermination = { _ in Task { await self.leave(id) } }
    continuation.yield(held)
    return stream
  }

  func open(in project: String?) -> NessaTerminal {
    let made = NessaTerminal(
      id: UUID().uuidString, title: "zsh", project: project, folder: "~/nessa-agent",
      runsOn: "MacBook Air", startedAtMs: sampleTime(minutesAgo: 0))
    held.append(made)
    rows[made.id] = [Self.quiet("~/nessa-agent split-panes")]
    typed[made.id] = ""
    tellList()
    return made
  }

  func show(_ id: String, fit: TerminalFit) throws -> ShownTerminal {
    guard rows[id] != nil else { throw WorkRefusal(code: "terminal_not_found") }
    let (messages, continuation) = AsyncThrowingStream<TerminalMessage, any Error>.makeStream()
    let view = UUID()
    views[view] = (id, continuation)
    fits[id] = fit
    continuation.onTermination = { _ in Task { await self.leave(view) } }
    continuation.yield(.ready(fit))
    continuation.yield(.modes(TerminalModes(bracketedPaste: true)))
    continuation.yield(screen(id))
    if let ended = held.first(where: { $0.id == id && !$0.running }) {
      continuation.yield(.ended(status: ended.exitStatus))
    }
    keepWriting()
    return ShownTerminal(
      messages: messages, fit: { await self.resize(id, to: $0) },
      read: { await self.read(id, $0, for: view) })
  }

  func write(_ text: String, to id: String) throws {
    guard held.contains(where: { $0.id == id && $0.running }) else {
      throw WorkRefusal(code: "terminal_not_found")
    }
    for character in text {
      switch character {
      case "\r": run(typed[id] ?? "", in: id)
      case "\u{3}":
        rows[id, default: []].append(TerminalRow([TerminalRun("$ \(typed[id] ?? "")^C")]))
        typed[id] = ""
      case let character where character.unicodeScalars.allSatisfy { $0.value >= 32 }:
        typed[id, default: ""].append(character)
      default: break
      }
    }
    tellScreen(id)
  }

  func rename(_ id: String, to title: String) {
    held = held.map { $0.id == id ? $0.renamed(title) : $0 }
    tellList()
  }

  func close(_ id: String) {
    held.removeAll { $0.id == id }
    rows[id] = nil
    for view in views.values where view.id == id { view.told.finish() }
    tellList()
  }

  private func run(_ command: String, in id: String) {
    rows[id, default: []].append(TerminalRow([TerminalRun("$ \(command)")]))
    typed[id] = ""
    switch command {
    case "": break
    case "clear": rows[id] = []
    case "seq": rows[id]?.append(contentsOf: (1...900).map { TerminalRow([TerminalRun("\($0)")]) })
    default: rows[id]?.append(Self.quiet("sample data: nothing runs here"))
    }
  }

  private func screen(_ id: String) -> TerminalMessage {
    let all = whole(id)
    let count = fits[id]?.rows ?? 24
    let above = max(0, all.count - count)
    var shown = Dictionary(uniqueKeysWithValues: all.dropFirst(above).enumerated().map { ($0, $1) })
    let last = all.count - above - 1
    for place in (last + 1)..<max(count, last + 1) { shown[place] = .empty }
    return .frame(
      cursor: TerminalCursor(column: all.last?.text.count ?? 0, row: max(0, last)), rows: shown,
      kept: TerminalKept(total: max(all.count, count), above: above))
  }
  private func whole(_ id: String) -> [TerminalRow] {
    let line = typed[id].map { [TerminalRow([TerminalRun("$ \($0)")])] } ?? [.empty]
    return (rows[id] ?? []) + (held.first { $0.id == id }?.running == true ? line : [])
  }
  private func read(_ id: String, _ range: Range<Int>, for view: UUID) {
    let all = whole(id)
    views[view]?.told.yield(
      .history(
        start: range.lowerBound, rows: Array(all.dropFirst(range.lowerBound).prefix(range.count)),
        kept: TerminalKept(total: all.count, above: max(0, all.count - (fits[id]?.rows ?? 24)))))
  }
  private func resize(_ id: String, to fit: TerminalFit) {
    fits[id] = fit
    for view in views.values where view.id == id { view.told.yield(.ready(fit)) }
    tellScreen(id)
  }
  private func tellScreen(_ id: String) {
    for view in views.values where view.id == id { view.told.yield(screen(id)) }
  }
  private func tellList() { for listener in listeners.values { listener.yield(held) } }
  private func leave(_ id: UUID) {
    listeners[id] = nil
    views[id] = nil
  }

  /// The development server says something now and then while it is watched.
  private func keepWriting() {
    guard writing == nil else { return }
    writing = Task {
      let files = ["pane-layout.ts", "split-panes.tsx", "panes.css"]
      var turn = 0
      while !views.isEmpty {
        try? await Task.sleep(for: .seconds(4))
        for id in Set(views.values.map(\.id)) where id.hasPrefix("dev") {
          let time = Date().formatted(date: .omitted, time: .standard)
          rows[id]?.append(contentsOf: [
            Self.quiet("\(time) hmr update"), TerminalRow([TerminalRun("  \(files[turn % 3])")]),
          ])
          tellScreen(id)
        }
        turn += 1
      }
      writing = nil
    }
  }

  private static func ink(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> TerminalInk {
    var ink = TerminalInk()
    ink.foreground = TerminalColor(red, green, blue)
    return ink
  }
  private static func quiet(_ text: String) -> TerminalRow {
    TerminalRow([TerminalRun(text, ink(161, 161, 161))])
  }
  private static func plain(_ text: String) -> TerminalRow { TerminalRow([TerminalRun(text)]) }

  private static let projects = ["ch_aaaaaaaaaa", "ch_bbbbbbbbbb"]
  private static let first: [NessaTerminal] = projects.flatMap { project in
    [
      NessaTerminal(
        id: "dev-\(project)", title: "pnpm dev", command: true, project: project,
        folder: "~/nessa-agent", runsOn: "MacBook Air", startedAtMs: sampleTime(minutesAgo: 12)),
      NessaTerminal(
        id: "watch-\(project)", title: "cargo watch", project: project,
        folder: "~/nessa-agent/gateway", runsOn: "MacBook Air",
        startedAtMs: sampleTime(minutesAgo: 130)),
      NessaTerminal(
        id: "test-\(project)", title: "pnpm test panes", command: true, project: project,
        folder: "~/nessa-agent", runsOn: "MacBook Air", startedAtMs: sampleTime(minutesAgo: 10),
        running: false, exitStatus: 0, endedAtMs: sampleTime(minutesAgo: 9), status: "64 passed"),
      NessaTerminal(
        id: "push-\(project)", title: "git push", command: true, project: project,
        folder: "~/nessa-agent", runsOn: "MacBook Air", startedAtMs: sampleTime(minutesAgo: 61),
        running: false, exitStatus: 1, endedAtMs: sampleTime(minutesAgo: 60)),
    ]
  }
  private static let firstRows: [String: [TerminalRow]] = Dictionary(
    uniqueKeysWithValues: first.map { terminal in
      let head = [quiet("~/nessa-agent split-panes"), plain("$ \(terminal.title)"), .empty]
      let rest: [TerminalRow]
      switch terminal.title {
      case "pnpm dev":
        rest = [
          TerminalRow([TerminalRun("VITE v7.2  ready in 612 ms", ink(99, 208, 122))]), .empty,
          plain("Local   http://localhost:5173/"), quiet("Network use --host to expose"), .empty,
          quiet("9:38:12 hmr update"), plain("  split-panes.tsx"), quiet("9:39:40 hmr update"),
          plain("  pane-layout.ts, panes.css"),
          TerminalRow([TerminalRun("9:40:02 warning", ink(242, 178, 122))]),
          plain("  legacy-columns.tsx is not used"), quiet("9:41:07 hmr update"),
          plain("  pane-layout.ts"),
        ]
      case "pnpm test panes":
        rest = [
          TerminalRow([TerminalRun(" 64 passed", ink(99, 208, 122)), TerminalRun(" (2.1s)")])
        ]
      case "git push":
        rest = [
          TerminalRow([
            TerminalRun(" ! [rejected]", ink(255, 122, 114)),
            TerminalRun(" split-panes (fetch first)"),
          ]),
          plain("error: failed to push some refs"),
        ]
      default:
        rest = [
          plain("[Running 'cargo test']"),
          TerminalRow([TerminalRun("[Finished running]", ink(99, 208, 122))]),
        ]
      }
      return (terminal.id, head + rest)
    })
}

extension NessaTerminal {
  fileprivate func renamed(_ title: String) -> NessaTerminal {
    NessaTerminal(
      id: id, title: title, command: command, project: project, chat: chat, folder: folder,
      runsOn: runsOn, startedAtMs: startedAtMs, running: running, exitStatus: exitStatus,
      endedAtMs: endedAtMs, status: status)
  }
}
