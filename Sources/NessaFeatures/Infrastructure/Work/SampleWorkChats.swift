import Foundation

/// Chats of an agent at work, for development builds: one it is working in, with a plan and
/// steps, one waiting to push, one waiting for an answer, one that left a decision, and one that
/// asks for more freedom.
enum SampleWorkChats {
  typealias Chat = (summary: NessaConversation, view: NessaConversationView)

  static func all(channel: String) -> [Chat] {
    [
      chat(1, "Split panes for the chat", working, channel: channel),
      chat(2, "Push the split panes", pushing, channel: channel),
      chat(3, "What a fifth chat does", asking, channel: channel),
      chat(4, "Where panes are kept", deciding, ask: decision, channel: channel),
      chat(5, "Update the packages", wishing, ask: wish, channel: channel),
    ]
  }

  private static func name(_ number: Int) -> String {
    String(format: "00000000-0000-4000-9000-%012d", number)
  }

  private static let made = [
    ChatArtifact(
      artifactId: "art-5", name: "panes.html", title: "Split panes, try it", mediaType: "text/html"),
    ChatArtifact(
      artifactId: "art-2", name: "release-plan.md", title: "Release plan",
      mediaType: "text/markdown"),
  ]

  private static func chat(
    _ number: Int, _ title: String, _ view: (String) -> NessaConversationView,
    ask: OwnerAsk? = nil, channel: String
  ) -> Chat {
    let id = name(number)
    var view = view(id)
    view.serverNowMs = sampleTime(minutesAgo: 0)
    view.lease = ChatLease(environment: "here")
    view.artifacts = made
    return (
      NessaConversation(
        conversationId: id, title: title,
        preview: view.messages.compactMap(\.displayBubbles.last).last?.text,
        updatedAtMs: sampleTime(minutesAgo: Double(number)),
        running: view.messages.contains { $0.status == "running" }, channelId: channel, ask: ask),
      view
    )
  }

  private static func working(_ id: String) -> NessaConversationView {
    let first = said(
      id + "-1", "Can the chat area hold more than one chat side by side?",
      [
        .say(
          "Yes. The shell already owns one split view for the sidebars, so the panes go in a second one inside it."
        ),
        .say(
          """
          Each pane stores a **fraction** of the chat area rather than a pixel width, so:

          - Resizing the window keeps every pane’s proportions.
          - A new pane takes its share from the one it was dropped beside.
          """),
      ])
    let second = said(
      id + "-2", "Good. Cap it at four, past that nothing is readable at 1440.",
      capping + [
        .say(
          "Capped at four. Dropping another replaces the pane under the pointer instead, and the drop target says so before you let go."
        ),
        .call(
          Call("edit", input: #"{"file_path":"src/desktop/workspace/model/pane-layout.test.ts"}"#)),
      ], running: true)
    var also = NessaTurn(
      executionId: id + "-3", userText: "And keep the widths when one closes.", status: "injected",
      error: nil, parts: [])
    also.steeringTarget = second.id
    also.steeringOffset = capping.count
    var view = NessaConversationView(
      conversationId: id, messages: [first, second, also], permissions: [], truncated: false,
      interactionViewError: nil, runtime: NessaRuntime(agent: "claude", workspace: "/sample/nessa-agent"))
    view.plan = NessaPlan(
      version: id + "-2/plan", executionId: id + "-2",
      steps: [
        .init(text: "Give each pane a share of the width", status: .done),
        .init(text: "Stop at four panes", status: .done),
        .init(text: "Move the old column styles over", status: .skipped, note: "Nothing uses them"),
        .init(text: "Test what a drop does", status: .running),
        .init(text: "Write down why four", status: .pending),
      ], running: true)
    return view
  }

  private static func pushing(_ id: String) -> NessaConversationView {
    let turn = said(
      id + "-1", "Good. Cap it at four, past that nothing is readable at 1440.",
      capping + [.say("All pane tests pass. I’ll push the branch and open the pull request.")],
      running: true)
    var push = NessaPermission(
      review: String(repeating: "3", count: 32), executionId: turn.id, permissionId: "push",
      title: "git push origin split-panes", toolName: "Bash",
      argumentsJson: #"{"command":"git push origin split-panes"}"#,
      options: [
        .init(id: "once", label: "Allow once", effect: "allow", remembers: false),
        .init(id: "always", label: "Always allow git push in this project", effect: "allow", remembers: true),
        .init(id: "deny", label: "Deny", effect: "deny", remembers: false),
      ])
    push.push = .init(
      remote: "origin", branch: "split-panes",
      commits: [
        .init(id: "4f1c2ab", title: "Cap the panes at four"),
        .init(id: "9b07d3e", title: "Say where a drop lands"),
        .init(id: "c61e550", title: "Test the drop rule"),
      ])
    return NessaConversationView(
      conversationId: id, messages: [turn], permissions: [push], truncated: false,
      interactionViewError: nil, runtime: NessaRuntime(agent: "claude", workspace: "/sample/nessa-agent"))
  }

  private static func asking(_ id: String) -> NessaConversationView {
    let turn = said(
      id + "-1", "Can the chat area hold more than one chat side by side?",
      (1...4).map { .call(Call("read", input: "{\"file_path\":\"src/desktop/workspace/ui/panes/\($0).tsx\"}", seconds: 0.5)) }
        + [.say("Four panes is the most that stays readable, so I need a rule for the fifth.")],
      running: true)
    var view = NessaConversationView(
      conversationId: id, messages: [turn], permissions: [], truncated: false,
      interactionViewError: nil, runtime: NessaRuntime(agent: "claude", workspace: "/sample/nessa-agent"))
    let question = NessaQuestion(
      question: "sample-question", executionId: turn.id, questionId: "1", message: "",
      asks: [
        .init(
          key: "fifth", prompt: "What should a fifth chat do?",
          options: [
            .init(
              value: "replace", label: "Replace the pane under it",
              description: "Nothing moves, and the old chat stays in the list."),
            .init(
              value: "window", label: "Open in a new window",
              description: "Needs a second window on every machine."),
            .init(
              value: "refuse", label: "Refuse the drop",
              description: "The chat springs back to the list."),
          ])
      ])
    view.questions = [NessaQuestionEntry(question: question.question, message: "")]
    view.asked = [question]
    return view
  }

  /// Names other chats every way an agent can: its own words linked to a message, a chat's bare
  /// id, one nobody has, and the report of a chat it gave work to.
  private static func deciding(_ id: String) -> NessaConversationView {
    let first = said(
      id + "-1", "Keep the panes where I left them when I open the app again.",
      [
        .say(
          """
          The panes can be kept in two places.

          - [How a pane gets its width](\(ChatAddress(chat: name(1), turn: .init(id: name(1) + "-1", reply: true)).text)) says why a share is kept, not a width.
          - The push waits in `\(name(2))`.
          - An older try, [the pane list](nessa://session/\(name(99))), is gone.
          """)
      ])
    var report = said(
      id + "-2",
      "[Thread report] Thread \(name(3)) finished the turn you sent it (execution sample): completed.\n\nThe fifth chat takes the place of the one under it.",
      [.say("That settles the fifth chat. I’ve put the other choice to you and wait for it.")])
    report.agent = NessaAgentSource(sessionId: name(3), turnId: "sample")
    return NessaConversationView(
      conversationId: id, messages: [first, report], permissions: [], truncated: false,
      interactionViewError: nil,
      runtime: NessaRuntime(agent: "claude", workspace: "/sample/nessa-agent"))
  }
  private static let decision = OwnerAsk(
    askId: String(repeating: "4", count: 32), question: "Where should the panes be kept?",
    choices: [
      .init(
        label: "With the window", consequence: "Each window opens as it was left.", undo: .easy,
        effort: .small, pros: ["Works offline"], cons: ["Not shared between computers"]),
      .init(
        label: "With the account", consequence: "Every computer opens the same panes.",
        undo: .costly, effort: .large, pros: ["The same everywhere"],
        cons: ["Two computers can overwrite each other"]),
    ], recommended: 0, reason: "Panes fit one screen, and screens differ.",
    summary: "Today they are gone once the app closes.",
    background: """
      A pane’s share of the width is kept as a fraction, so it fits any window.

      Kept with the account, a laptop would open the four panes of a wide screen, as in \
      [the chat about panes](nessa://session/00000000-0000-4000-9000-000000000001).
      """)

  private static func wishing(_ id: String) -> NessaConversationView {
    rested(
      id, "Update every package and fix what breaks.",
      "This takes many small commands. I’ve asked you for more freedom in this chat.")
  }
  private static let wish = OwnerAsk(
    askId: String(repeating: "5", count: 32), question: "Let me work without asking?",
    choices: [
      .init(label: "Approve", consequence: "I start at once."),
      .init(label: "Not now", consequence: "I ask before each command."),
    ], recommended: 0, reason: "About forty commands would each stop to ask.",
    access: .init(
      mode: .auto,
      grants: [
        "Changes files in this project", "Runs commands in this project",
        "Still asks before anything risky",
      ]))

  private static func rested(_ id: String, _ asked: String, _ answer: String)
    -> NessaConversationView
  {
    NessaConversationView(
      conversationId: id, messages: [said(id + "-1", asked, [.say(answer)])], permissions: [],
      truncated: false, interactionViewError: nil, runtime: NessaRuntime(agent: "claude", workspace: "/sample/nessa-agent"))
  }

  private static let capping: [Piece] = {
    let layout = "src/desktop/workspace/model/pane-layout.ts"
    let test = #"{"command":"pnpm test panes","description":"Ran the pane tests"}"#
    return [
      .call(Call("search", input: #"{"pattern":"SplitView"}"#, details: "src/desktop/shell/split-view.tsx\nsrc/desktop/shell/shell.tsx", seconds: 1)),
      .call(Call("read", input: #"{"file_path":"src/desktop/shell/split-view.tsx"}"#, seconds: 0.5)),
      .call(Call("read", input: #"{"file_path":"src/desktop/shell/shell.tsx"}"#, seconds: 0.5)),
      .call(Call("read", input: #"{"file_path":"src/desktop/workspace/ui/panes/split-panes.tsx"}"#, seconds: 0.5)),
      .call(Call("read", input: #"{"file_path":"src/desktop/workspace/ui/panes/panes.css"}"#, seconds: 0.5)),
      .call(
        Call(
          "edit", seconds: 6,
          changes: [
            .init(
              path: layout,
              before: "export function nextPane(count: number) {\n  return count + 1\n}\n",
              after:
                "export const maxPanes = 4\n\nexport function nextPane(count: number) {\n  return Math.min(count + 1, maxPanes)\n}\n"
            )
          ])),
      .call(
        Call(
          "execute", input: test,
          details: "✓ fractionsFor shares the width\n✗ dropInto keeps four panes\n  expected 4, received 5\n  pane-layout.test.ts:21",
          seconds: 9, failed: true)),
      .call(
        Call(
          "edit", seconds: 3,
          changes: [
            .init(path: layout, before: "  panes.push(id)\n", after: "  panes[under] = id\n")
          ])),
      .call(Call("execute", input: test, details: "✓ fractionsFor shares the width\n✓ dropInto keeps four panes", seconds: 8)),
    ]
  }()

  private struct Call {
    let kind: String
    var input = ""
    var details = ""
    var seconds: Double?
    var failed = false
    var changes: [NessaTool.Change]?
    init(
      _ kind: String, input: String = "", details: String = "", seconds: Double? = nil,
      failed: Bool = false, changes: [NessaTool.Change]? = nil
    ) {
      self.kind = kind
      self.input = input
      self.details = details
      self.seconds = seconds
      self.failed = failed
      self.changes = changes
    }
  }
  private enum Piece {
    case say(String)
    case call(Call)
  }

  /// A turn whose calls came one after another; one that names no seconds still runs.
  private static func said(
    _ id: String, _ words: String, _ pieces: [Piece], running: Bool = false
  ) -> NessaTurn {
    var parts: [NessaPart] = []
    var tools: [NessaTool] = []
    var at = sampleTime(minutesAgo: 2)
    for (offset, piece) in pieces.enumerated() {
      switch piece {
      case .say(let text):
        parts.append(
          NessaPart(offset: offset, kind: "text", text: text, messageId: "\(id)-m\(offset)"))
      case .call(let call):
        let name = "\(offset)"
        parts.append(
          NessaPart(offset: offset, kind: "tool", text: "", messageId: nil, toolId: name))
        let start = call.seconds == nil ? sampleTime(minutesAgo: 41 / 60) : at
        let end = call.seconds.map { at + $0 * 1000 }
        tools.append(
          NessaTool(
            executionId: id, toolId: name, title: "", kind: call.kind,
            status: end == nil ? "running" : call.failed ? "failed" : "completed",
            details: call.details, input: call.input, startedAtMs: start, endedAtMs: end,
            changes: call.changes))
        at = end ?? at
      }
    }
    var turn = NessaTurn(
      executionId: id, userText: words, status: running ? "running" : "completed", error: nil,
      parts: parts)
    turn.tools = tools
    return turn
  }
}
