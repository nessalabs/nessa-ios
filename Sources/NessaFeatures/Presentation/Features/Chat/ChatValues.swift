import Foundation
import NessaDesignSystem

/// Plain value representing one message bubble in a chat transcript.
public struct ChatMessageValue: Identifiable, Equatable, Sendable {
  public enum Sender: Equatable, Sendable {
    case person
    case agent(name: String, agentID: String?)
  }

  public let id: String
  public let sender: Sender
  public let text: String
  public let timestamp: String?
  public let errorText: String?
  public let canRetry: Bool

  public init(
    id: String,
    sender: Sender,
    text: String,
    timestamp: String? = nil,
    errorText: String? = nil,
    canRetry: Bool = false
  ) {
    self.id = id
    self.sender = sender
    self.text = text
    self.timestamp = timestamp
    self.errorText = errorText
    self.canRetry = canRetry
  }
}

/// One tool call inside a collapsed tool-calls group.
public struct ChatToolCallValue: Identifiable, Equatable, Sendable {
  public enum Kind: String, Equatable, Sendable {
    case read
    case edit
    case check
    case command
    case other

    public var icon: NessaIconName {
      switch self {
      case .read: .file
      case .edit: .diff
      case .check: .tasks
      case .command: .terminal
      case .other: .layers
      }
    }
  }

  public let id: String
  public let kind: Kind
  public let title: String
  public let detail: String?
  public let duration: String?

  public init(
    id: String,
    kind: Kind,
    title: String,
    detail: String? = nil,
    duration: String? = nil
  ) {
    self.id = id
    self.kind = kind
    self.title = title
    self.detail = detail
    self.duration = duration
  }
}

/// Consecutive tool calls folded into one summary line inside the chat transcript.
public struct ChatToolGroupValue: Identifiable, Equatable, Sendable {
  public let id: String
  public let calls: [ChatToolCallValue]

  public init(id: String, calls: [ChatToolCallValue]) {
    self.id = id
    self.calls = calls
  }

  /// Concise one-line summary such as `"Read 5 files, ran 2 checks"`.
  public var summaryText: String {
    guard !calls.isEmpty else { return "No tool calls" }

    var reads = 0
    var edits = 0
    var checks = 0
    var commands = 0
    var others = 0

    for call in calls {
      switch call.kind {
      case .read: reads += 1
      case .edit: edits += 1
      case .check: checks += 1
      case .command: commands += 1
      case .other: others += 1
      }
    }

    var clauses: [String] = []
    if reads > 0 {
      clauses.append(reads == 1 ? "Read 1 file" : "Read \(reads) files")
    }
    if edits > 0 {
      clauses.append(edits == 1 ? "edited 1 file" : "edited \(edits) files")
    }
    if checks > 0 {
      clauses.append(checks == 1 ? "ran 1 check" : "ran \(checks) checks")
    }
    if commands > 0 {
      clauses.append(commands == 1 ? "ran 1 command" : "ran \(commands) commands")
    }
    if others > 0 {
      clauses.append(others == 1 ? "1 other step" : "\(others) other steps")
    }

    guard let first = clauses.first else { return "No tool calls" }
    let capitalizedFirst = first.prefix(1).uppercased() + first.dropFirst()
    let remaining = clauses.dropFirst()
    return ([capitalizedFirst] + remaining).joined(separator: ", ")
  }
}

/// Summary of changed files associated with a chat.
public struct ChatChangesSummaryValue: Equatable, Sendable {
  public let fileCount: Int
  public let additions: Int
  public let deletions: Int

  public init(fileCount: Int, additions: Int, deletions: Int) {
    self.fileCount = fileCount
    self.additions = additions
    self.deletions = deletions
  }

  public var title: String {
    fileCount == 1 ? "1 changed file" : "\(fileCount) changed files"
  }
}

/// Artifact entry shown inside the chat details panel.
public struct ChatArtifactSummaryValue: Identifiable, Equatable, Sendable {
  public let id: String
  public let title: String
  public let subtitle: String?

  public init(id: String, title: String, subtitle: String? = nil) {
    self.id = id
    self.title = title
    self.subtitle = subtitle
  }
}

/// Plain values rendered in the chat details sheet/panel.
public struct ChatDetailsValue: Equatable, Sendable {
  public let title: String
  public let environmentProperties: [NessaPropertyItem]
  public let agentProperties: [NessaPropertyItem]
  public let artifacts: [ChatArtifactSummaryValue]

  public init(
    title: String,
    environmentProperties: [NessaPropertyItem] = [],
    agentProperties: [NessaPropertyItem] = [],
    artifacts: [ChatArtifactSummaryValue] = []
  ) {
    self.title = title
    self.environmentProperties = environmentProperties
    self.agentProperties = agentProperties
    self.artifacts = artifacts
  }
}

/// Ordered transcript item rendered in ``ChatScreen``.
public enum ChatTimelineEntry: Identifiable, Equatable, Sendable {
  case message(ChatMessageValue)
  case toolGroup(ChatToolGroupValue)

  public var id: String {
    switch self {
    case .message(let message): "msg-\(message.id)"
    case .toolGroup(let group): "tools-\(group.id)"
    }
  }
}

/// Plain values rendered by ``ChatScreen``.
public struct ChatScreenValues: Equatable, Sendable {
  public let title: String
  public let subtitle: String?
  public let agentID: String?
  public let entries: [ChatTimelineEntry]
  public let planSteps: [NessaStepList.Step]
  public let changes: ChatChangesSummaryValue?
  public let details: ChatDetailsValue
  public let isWorking: Bool
  public let isSending: Bool
  public let pendingQuestionTitle: String?

  public init(
    title: String,
    subtitle: String? = nil,
    agentID: String? = nil,
    entries: [ChatTimelineEntry] = [],
    planSteps: [NessaStepList.Step] = [],
    changes: ChatChangesSummaryValue? = nil,
    details: ChatDetailsValue = ChatDetailsValue(title: "Chat details"),
    isWorking: Bool = false,
    isSending: Bool = false,
    pendingQuestionTitle: String? = nil
  ) {
    self.title = title
    self.subtitle = subtitle
    self.agentID = agentID
    self.entries = entries
    self.planSteps = planSteps
    self.changes = changes
    self.details = details
    self.isWorking = isWorking
    self.isSending = isSending
    self.pendingQuestionTitle = pendingQuestionTitle
  }
}

/// Closures invoked by ``ChatScreen`` in response to user interactions.
public struct ChatScreenActions {
  public let onBack: (() -> Void)?
  public let onSend: () -> Void
  public let onStop: () -> Void
  public let onRetryMessage: (String) -> Void
  public let onAttach: (() -> Void)?
  public let onVoice: (() -> Void)?
  public let onOpenChanges: () -> Void
  public let onOpenQuestion: () -> Void
  public let onSelectArtifact: (String) -> Void

  public init(
    onBack: (() -> Void)? = nil,
    onSend: @escaping () -> Void = {},
    onStop: @escaping () -> Void = {},
    onRetryMessage: @escaping (String) -> Void = { _ in },
    onAttach: (() -> Void)? = nil,
    onVoice: (() -> Void)? = nil,
    onOpenChanges: @escaping () -> Void = {},
    onOpenQuestion: @escaping () -> Void = {},
    onSelectArtifact: @escaping (String) -> Void = { _ in }
  ) {
    self.onBack = onBack
    self.onSend = onSend
    self.onStop = onStop
    self.onRetryMessage = onRetryMessage
    self.onAttach = onAttach
    self.onVoice = onVoice
    self.onOpenChanges = onOpenChanges
    self.onOpenQuestion = onOpenQuestion
    self.onSelectArtifact = onSelectArtifact
  }
}
