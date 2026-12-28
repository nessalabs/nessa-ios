import Foundation

/// One thing an agent did, in words a person reads: "Edited pane-layout.ts". Files read one after
/// another are one step.
public struct ChatStep: Identifiable, Sendable, Equatable {
  public enum Kind: Sendable, Equatable { case read, edit, search, run, site, tool }
  public enum State: Sendable, Equatable { case running, done, failed, stopped }
  public let id: String
  public let kind: Kind
  public let state: State
  /// The calls it stands for; more than one only for files read.
  public let tools: [NessaTool]

  /// How long it took, on the gateway's clock; nil while it runs or where no time was kept.
  public var duration: TimeInterval? {
    let starts = tools.compactMap(\.startedAtMs)
    let ends = tools.compactMap(\.endedAtMs)
    guard ends.count == tools.count, let start = starts.min(), let end = ends.max(), end >= start
    else { return nil }
    return (end - start) / 1000
  }
  public var startedAtMs: Double? { tools.compactMap(\.startedAtMs).min() }
  /// `duration` as a person says it: "9s", "2m 5s", "1h 3m".
  public static func words(for duration: TimeInterval) -> String {
    let seconds = max(1, Int(duration.rounded()))
    if seconds < 60 { return "\(seconds)s" }
    if seconds < 3600 { return "\(seconds / 60)m \(seconds % 60)s" }
    return "\(seconds / 3600)h \(seconds % 3600 / 60)m"
  }

  /// What it did, or does now while it runs.
  public var words: String {
    let words = tools.count > 1 ? readWords : StepWords.of(tools[0], running: state == .running)
    switch state {
    case .failed: return words + ", failed"
    case .stopped: return words + ", stopped"
    case .running, .done: return words
    }
  }
  private var readWords: String {
    let files = Set(tools.map { StepWords.path(of: $0) ?? $0.id }).count
    let names = files == 1 ? StepWords.path(of: tools[0]).map(StepWords.name) : nil
    return names.map { "Read \($0)" } ?? "Read \(files) files"
  }

  /// The files it changed, when the agent said what changed in them.
  public var changes: [NessaTool.Change] { tools.flatMap { $0.changes ?? [] } }
  /// What it answered, without a terminal's colour codes. An edit's changes say more than its text.
  public var output: String? {
    guard tools.count == 1, kind != .read, changes.isEmpty else { return nil }
    let text = StepWords.plain(tools[0].details).trimmingCharacters(in: .newlines)
    return text.allSatisfy(\.isWhitespace) ? nil : text
  }
  /// What a helper agent did inside it.
  public var inner: [NessaTool.Inner] { tools.count == 1 ? tools[0].steps ?? [] : [] }
  public var opens: Bool { output != nil || !changes.isEmpty || !inner.isEmpty || tools.count > 1 }

  /// `tools` in order as steps; `ended` once their turn did, so nothing in it still runs.
  public static func steps(_ tools: [NessaTool], ended: Bool) -> [ChatStep] {
    var steps: [ChatStep] = []
    for tool in tools {
      let kind = kind(of: tool)
      let state = state(of: tool, ended: ended)
      if kind == .read, state == .done, let last = steps.last, last.kind == .read,
        last.state == .done
      {
        steps[steps.count - 1] = ChatStep(
          id: last.id, kind: .read, state: .done, tools: last.tools + [tool])
      } else {
        steps.append(ChatStep(id: tool.id, kind: kind, state: state, tools: [tool]))
      }
    }
    return steps
  }

  static func state(of tool: NessaTool, ended: Bool) -> State {
    switch tool.status {
    case "pending", "running": ended && tool.backgroundTaskId == nil ? .stopped : .running
    case "failed": .failed
    default: .done
    }
  }
  /// Whether files may differ once the call ended.
  static func mayChangeFiles(_ tool: NessaTool) -> Bool {
    let kind = kind(of: tool)
    return kind == .edit || kind == .run
  }
  static func kind(of tool: NessaTool) -> Kind { kind(tool.kind, isMCP: tool.mcp != nil) }
  public static func kind(_ kind: String, isMCP: Bool = false) -> Kind {
    switch kind {
    case "read": .read
    case "edit", "delete", "move": .edit
    case "search": .search
    case "fetch": .site
    case "execute": .run
    default: isMCP ? .tool : kind.isEmpty ? .tool : .run
    }
  }
}

/// The steps an agent took between two things it said.
public struct StepRun: Identifiable, Sendable, Equatable {
  /// Its first call's place in the turn, which nothing read later renames.
  public let id: String
  public let steps: [ChatStep]
  /// The one line it shows in the chat, about what is behind it; nil while its first step runs,
  /// which the chat's last line names.
  public var summary: String? {
    let taken = steps.count { $0.state != .running }
    guard taken != 1 else { return steps.first { $0.state != .running }?.words }
    return taken == 0 ? nil : "Ran \(taken) tools"
  }
  /// The step being taken now.
  public var running: ChatStep? { steps.last { $0.state == .running } }
}

/// What an agent's side of a turn holds, in the order it happened.
public enum TurnEntry: Identifiable, Sendable, Equatable {
  case message(MessageFragment)
  case steps(StepRun)
  /// A message of the person's that joined the turn here.
  case joined(NessaTurn)
  public var id: String {
    switch self {
    case .message(let fragment): fragment.id
    case .steps(let run): "steps:" + run.id
    case .joined(let turn): "joined:" + turn.id
    }
  }
}

extension NessaTurn {
  /// Every step of the turn, oldest first.
  public var runs: [StepRun] {
    entries.compactMap {
      if case .steps(let run) = $0 { return run }
      return nil
    }
  }

  /// The agent's side of the turn: its text, joined where adjacent text parts of one try carry
  /// the same provider message, the steps between, and each message that joined it where it
  /// joined. Each fragment is named by its parts' anchors, which no reading renames.
  public var entries: [TurnEntry] {
    var order: [String: Int] = [:]
    for execution in executions + parts.map({ $0.execution ?? executionId })
    where order[execution] == nil {
      order[execution] = order.count
    }
    func place(_ part: NessaPart) -> (Int, Int) {
      (order[part.execution ?? executionId] ?? 0, part.offset)
    }
    func place(_ message: NessaTurn) -> (Int, Int) {
      (message.steeringTarget.flatMap { order[$0] } ?? 0, message.steeringOffset ?? 0)
    }
    let sorted = parts.sorted { place($0) < place($1) }
    var joining = joined.filter(\.hasPersonContent).sorted { place($0) < place($1) }[...]
    let byID = Dictionary((tools ?? []).map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
    let ended = !awaitsReply
    var result: [TurnEntry] = []
    var fragment: MessageFragment?
    var run: (id: String, tools: [NessaTool])?
    func closeRun() {
      guard let taken = run else { return }
      result.append(.steps(StepRun(id: taken.id, steps: ChatStep.steps(taken.tools, ended: ended))))
      run = nil
    }
    func closeFragment() {
      // A reply whose first words are only spacing so far has nothing to show yet: it would be
      // an empty bubble flashing in where the typing bubble was, and would part the steps
      // around it.
      if let said = fragment, !said.text.allSatisfy(\.isWhitespace) {
        closeRun()
        result.append(.message(said))
      }
      fragment = nil
    }
    var previous: NessaPart?
    func join(_ message: NessaTurn) {
      closeFragment()
      closeRun()
      previous = nil
      result.append(.joined(message))
    }
    for part in sorted {
      let execution = part.execution ?? executionId
      let continues =
        part.kind == "text" && part.messageId != nil && fragment != nil
        && previous?.kind == "text" && previous?.messageId == part.messageId
        && (previous?.execution ?? executionId) == execution
      // What the agent was saying as the message joined is said to its end first.
      while !continues, let message = joining.first, place(message) <= place(part) {
        join(message)
        joining = joining.dropFirst()
      }
      let anchor = MessageFragment.anchor(execution: execution, offset: part.offset)
      switch part.kind {
      case "text", "local_notice":
        if continues {
          fragment?.text += part.text
          fragment?.anchors.append(anchor)
        } else {
          closeFragment()
          fragment = MessageFragment(anchors: [anchor], text: part.text)
        }
        previous = part
      case "tool":
        closeFragment()
        previous = nil
        guard let toolId = part.toolId, let tool = byID[execution + ":" + toolId], !tool.setsPlan
        else { continue }
        if run == nil { run = (anchor, []) }
        run?.tools.append(tool)
      default:
        closeFragment()
        previous = nil
      }
    }
    closeFragment()
    closeRun()
    joining.forEach(join)
    return result
  }
}

extension NessaTool {
  /// The call that sets the agent's plan, which is shown as the plan and never as a step.
  var setsPlan: Bool {
    if let mcp { return mcp.server == "nessa-agents" && mcp.tool == "update_plan" }
    return title == "mcp__nessa-agents__update_plan" || title == "mcp__nessa_agents__update_plan"
  }
}
