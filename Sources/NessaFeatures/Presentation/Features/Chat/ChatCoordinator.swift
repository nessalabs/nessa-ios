import NessaDesignSystem
import SwiftUI

/// Coordinator bridging ``MessagesViewModel`` and ``OutgoingMessagesViewModel`` to ``ChatScreen``.
///
/// Preserves existing send, retry, stop, attachment, dictation, and approval behaviors
/// while keeping ``ChatScreen`` purely presentational.
struct ChatCoordinator: View {
  private let store: MessagesViewModel
  private let outgoing: OutgoingMessagesViewModel
  private let conversationID: String
  private let gatewayEntry: GatewayEntryKey?
  private let work: WorkContext?
  private let onBack: (() -> Void)?
  private let onAttach: (() -> Void)?
  private let onOpenChanges: () -> Void
  private let onOpenQuestion: (NessaPermission) -> Void
  private let onOpenArtifact: (String) -> Void

  @State private var draft = ""
  @State private var dictation: DictationViewModel?

  init(
    store: MessagesViewModel,
    outgoing: OutgoingMessagesViewModel,
    conversationID: String,
    gatewayEntry: GatewayEntryKey? = nil,
    dictation: DictationViewModel? = nil,
    work: WorkContext? = nil,
    onBack: (() -> Void)? = nil,
    onAttach: (() -> Void)? = nil,
    onOpenChanges: @escaping () -> Void = {},
    onOpenQuestion: @escaping (NessaPermission) -> Void = { _ in },
    onOpenArtifact: @escaping (String) -> Void = { _ in }
  ) {
    self.store = store
    self.outgoing = outgoing
    self.conversationID = conversationID
    self.gatewayEntry = gatewayEntry
    self._dictation = State(initialValue: dictation)
    self.work = work
    self.onBack = onBack
    self.onAttach = onAttach
    self.onOpenChanges = onOpenChanges
    self.onOpenQuestion = onOpenQuestion
    self.onOpenArtifact = onOpenArtifact
  }

  var body: some View {
    let view = store.shownView(conversationID)
    let pendingPermission = view?.permissions.first

    ChatScreen(
      values: makeValues(from: view, pendingPermission: pendingPermission),
      draft: $draft,
      actions: ChatScreenActions(
        onBack: onBack,
        onSend: sendDraft,
        onStop: stopRunningTurn,
        onRetryMessage: retryMessage,
        onAttach: onAttach,
        onVoice: dictation != nil ? toggleVoice : nil,
        onOpenChanges: onOpenChanges,
        onOpenQuestion: {
          if let pendingPermission {
            onOpenQuestion(pendingPermission)
          }
        },
        onSelectArtifact: onOpenArtifact
      )
    )
    .task(id: conversationID) {
      await store.refresh(conversationID)
    }
    .onChange(of: dictation?.transcriptRevision) { _, _ in
      guard let transcript = dictation?.transcript, !transcript.isEmpty else { return }
      draft = transcript
    }
  }

  // MARK: - Projection

  private func makeValues(
    from view: NessaConversationView?,
    pendingPermission: NessaPermission?
  ) -> ChatScreenValues {
    let agentName = store.agentName(for: conversationID)
    let agentID = view?.runtime?.agent ?? store.agentID(for: conversationID)
    let title = store.conversations.first { $0.id == conversationID }?.title ?? agentName

    var entries: [ChatTimelineEntry] = []
    let turns = view?.messages ?? []

    for turn in turns {
      let trimmedUser = turn.userText.trimmingCharacters(in: .whitespacesAndNewlines)
      if !trimmedUser.isEmpty {
        entries.append(
          .message(
            ChatMessageValue(
              id: "\(turn.id)-user",
              sender: .person,
              text: trimmedUser
            )
          )
        )
      }

      if let tools = turn.tools, !tools.isEmpty {
        let calls = tools.map { tool in
          ChatToolCallValue(
            id: tool.id,
            kind: classifyTool(kind: tool.kind, title: tool.title),
            title: tool.title,
            detail: tool.status
          )
        }
        entries.append(.toolGroup(ChatToolGroupValue(id: turn.id, calls: calls)))
      }

      for (index, bubble) in turn.bubbles.enumerated() {
        let trimmed = bubble.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { continue }
        entries.append(
          .message(
            ChatMessageValue(
              id: "\(turn.id)-agent-\(index)",
              sender: .agent(name: agentName, agentID: agentID),
              text: trimmed,
              errorText: index == turn.bubbles.count - 1 ? turn.error : nil
            )
          )
        )
      }

      if turn.bubbles.isEmpty, let error = turn.error {
        entries.append(
          .message(
            ChatMessageValue(
              id: "\(turn.id)-error",
              sender: .agent(name: agentName, agentID: agentID),
              text: "Turn did not finish.",
              errorText: error
            )
          )
        )
      }
    }

    let shownExecutions = Set(turns.flatMap { $0.executions + $0.joined.map(\.id) })
    let pendingOutgoing = outgoing.messages(in: conversationID, entry: gatewayEntry, shown: shownExecutions)
    for item in pendingOutgoing {
      let failureMessage: String?
      let canRetry: Bool
      if case .failed(let reason) = item.state {
        failureMessage = reason ?? "Couldn't send"
        canRetry = true
      } else {
        failureMessage = nil
        canRetry = false
      }

      entries.append(
        .message(
          ChatMessageValue(
            id: item.id.uuidString,
            sender: .person,
            text: item.text,
            errorText: failureMessage,
            canRetry: canRetry
          )
        )
      )
    }

    let running = turns.contains { $0.status == "running" }

    var envProperties: [NessaPropertyItem] = [
      .init(id: "host", label: "Runs on", value: ChatLease.place(view?.lease, computer: work?.computerName))
    ]
    if let workspace = view?.runtime?.workspace, !workspace.isEmpty {
      let folder = workspace.split(separator: "/").last.map(String.init) ?? workspace
      envProperties.append(.init(id: "folder", label: "Folder", value: folder))
    }

    let agentProperties: [NessaPropertyItem] = [
      .init(id: "agent", label: "Agent", value: agentName)
    ]

    let artifacts: [ChatArtifactSummaryValue] = (view?.artifacts ?? []).reversed().map { artifact in
      ChatArtifactSummaryValue(
        id: artifact.id,
        title: artifact.title ?? artifact.name,
        subtitle: artifact.mediaType
      )
    }

    return ChatScreenValues(
      title: title,
      subtitle: agentName,
      agentID: agentID,
      entries: entries,
      details: ChatDetailsValue(
        title: title,
        environmentProperties: envProperties,
        agentProperties: agentProperties,
        artifacts: artifacts
      ),
      isWorking: running,
      isSending: store.sending,
      pendingQuestionTitle: pendingPermission?.title
    )
  }

  private func classifyTool(kind: String, title: String) -> ChatToolCallValue.Kind {
    let lowerKind = kind.lowercased()
    let lowerTitle = title.lowercased()
    if lowerKind == "read" || lowerKind == "search" || lowerTitle.contains("read") {
      return .read
    }
    if lowerKind == "edit" || lowerKind == "delete" || lowerKind == "move" || lowerTitle.contains("edit") {
      return .edit
    }
    if lowerTitle.contains("test") || lowerTitle.contains("check") || lowerTitle.contains("verify") {
      return .check
    }
    if lowerKind == "execute" || lowerTitle.contains("shell") || lowerTitle.contains("run") {
      return .command
    }
    return .other
  }

  // MARK: - Actions

  private func sendDraft() {
    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    draft = ""
    Task {
      _ = await store.send(text, to: conversationID)
    }
  }

  private func stopRunningTurn() {
    guard let runningTurn = store.shownView(conversationID)?.messages.last(where: { $0.status == "running" }) else {
      return
    }
    let execution = store.currentExecution(runningTurn.id, in: conversationID)
    Task {
      await store.stopTurn(execution, in: conversationID)
    }
  }

  private func retryMessage(_ messageID: String) {
    let pending = outgoing.messages(in: conversationID, entry: gatewayEntry, shown: [])
    guard let failed = pending.first(where: { $0.id.uuidString == messageID }) else { return }
    Task {
      _ = await store.send(failed.text, to: conversationID)
    }
  }

  private func toggleVoice() {
    dictation?.toggle()
  }
}
