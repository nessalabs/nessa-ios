import Foundation

/// Where a task stands. Only its lead moves it to working, review and done; closing it
/// (done, canceled) ends every assignment.
public enum NessaTaskStatus: String, Sendable, CaseIterable {
  case backlog, todo, working, review, done, canceled

  /// Not done and not canceled.
  public var isOpen: Bool { self != .done && self != .canceled }
}

/// How soon a task matters.
public enum NessaTaskPriority: String, Sendable, CaseIterable {
  case none, urgent, high, medium, low

  /// Menu order: most pressing first, no priority last.
  public static let menuOrder: [NessaTaskPriority] = [.urgent, .high, .medium, .low, .none]
}

/// Who did something to a task.
public struct NessaTaskActor: Hashable, Sendable {
  public enum Kind: String, Sendable {
    /// Someone in the task's owner, or someone it is shared with.
    case person
    /// A conversation working on it: an agent.
    case thread
    /// The outside tracker the project takes its tasks from (GitHub).
    case tracker
    /// A kind a newer gateway names that this build does not know.
    case other
  }
  public let kind: Kind
  /// The principal id, the conversation id, or the tracker's source.
  public let id: String
  public init(kind: Kind, id: String) {
    self.kind = kind
    self.id = id
  }
  public var isAgent: Bool { kind == .thread }
}

/// One task as a list shows it: the gateway's issue card.
public struct NessaTask: Identifiable, Hashable, Sendable {
  public let id: String
  /// The task's number within its owner, shown as `#n`.
  public let number: Int
  /// The project (channel) it is in; `default` for the default channel.
  public let projectID: String
  public var title: String
  public var status: NessaTaskStatus
  public var priority: NessaTaskPriority
  public var labels: [String]
  /// The conversation leading the work, if one does.
  public var leadThreadID: String?
  public let createdBy: NessaTaskActor
  public let createdAtMs: Double
  public var updatedAtMs: Double
  /// The gateway's revision of this task, sent back with every change to it.
  public var version: UInt64
  /// Where the task stands in its feed's change order; a frame applies only above it.
  public var changeSeq: UInt64
  public var entryCount: Int

  public init(
    id: String, number: Int, projectID: String, title: String,
    status: NessaTaskStatus = .todo, priority: NessaTaskPriority = .none, labels: [String] = [],
    leadThreadID: String? = nil, createdBy: NessaTaskActor, createdAtMs: Double,
    updatedAtMs: Double, version: UInt64 = 0, changeSeq: UInt64 = 0, entryCount: Int = 0
  ) {
    self.id = id
    self.number = number
    self.projectID = projectID
    self.title = title
    self.status = status
    self.priority = priority
    self.labels = labels
    self.leadThreadID = leadThreadID
    self.createdBy = createdBy
    self.createdAtMs = createdAtMs
    self.updatedAtMs = updatedAtMs
    self.version = version
    self.changeSeq = changeSeq
    self.entryCount = entryCount
  }

  /// `#n`, as the list and the breadcrumb show it.
  public var reference: String { "#\(number)" }

  /// `"Studio · #n"` when a computer label is supplied (2+ computers), otherwise `"#n"`.
  public func reference(computerLabel: String?) -> String {
    let base = number == 0 ? "#…" : reference
    guard let computerLabel, !computerLabel.isEmpty else { return base }
    return "\(computerLabel) · \(base)"
  }
}

/// What changed in one timeline event.
public struct NessaTaskEvent: Hashable, Sendable {
  public enum Change: String, Sendable {
    case opened, statusChanged, priorityChanged, titleChanged, descriptionChanged
    case labelsChanged, parentChanged, handedTo, leadRemoved, helperAdded, helperRemoved
    case linked, unlinked, subIssueOpened
  }
  public let change: Change
  /// The value before and after: a status, a priority, a title or a description.
  public let from: String?
  public let to: String?
  public let toLabels: [String]
  /// A conversation working on the task.
  public let threadID: String?
  /// For `subIssueOpened`: the number of the task opened under this one.
  public let childNumber: Int?

  public init(
    change: Change, from: String? = nil, to: String? = nil, toLabels: [String] = [],
    threadID: String? = nil, childNumber: Int? = nil
  ) {
    self.change = change
    self.from = from
    self.to = to
    self.toLabels = toLabels
    self.threadID = threadID
    self.childNumber = childNumber
  }

  /// The status the event leaves the task in, for its glyph; nil for other changes.
  public var status: NessaTaskStatus? {
    switch change {
    case .statusChanged: to.flatMap(NessaTaskStatus.init(rawValue:))
    // An opened event's `to` is the status it opened in.
    case .opened: to.flatMap(NessaTaskStatus.init(rawValue:)) ?? .todo
    default: nil
    }
  }
}

/// One timeline entry, appended and never edited.
public struct NessaTaskEntry: Identifiable, Hashable, Sendable {
  public enum Content: Hashable, Sendable {
    /// Someone wrote it; `cut` when the body is the start of a longer one.
    case comment(body: String, cut: Bool)
    /// The task changed.
    case event(NessaTaskEvent)
  }
  public let id: String
  public let atMs: Double
  public let author: NessaTaskActor
  public let content: Content

  public init(id: String, atMs: Double, author: NessaTaskActor, content: Content) {
    self.id = id
    self.atMs = atMs
    self.author = author
    self.content = content
  }

  public var isComment: Bool {
    if case .comment = content { return true }
    return false
  }
}

/// A task read whole: its description in Markdown and its timeline, oldest first.
public struct NessaTaskDetail: Hashable, Sendable {
  public var task: NessaTask
  public var description: String
  /// The description is the start of a longer one.
  public var descriptionCut: Bool
  public var entries: [NessaTaskEntry]
  /// Older entries than these are kept on the gateway.
  public var moreEntries: Bool

  public init(
    task: NessaTask, description: String, descriptionCut: Bool = false,
    entries: [NessaTaskEntry] = [], moreEntries: Bool = false
  ) {
    self.task = task
    self.description = description
    self.descriptionCut = descriptionCut
    self.entries = entries
    self.moreEntries = moreEntries
  }
}

/// A task about to be made.
public struct NessaTaskDraft: Hashable, Sendable {
  public var projectID: String
  public var title: String
  public var description: String
  /// To do or Backlog; a task opens in To do and is parked when Backlog is chosen.
  public var status: NessaTaskStatus
  public var priority: NessaTaskPriority
  public var labels: [String]

  public init(
    projectID: String, title: String = "", description: String = "",
    status: NessaTaskStatus = .todo, priority: NessaTaskPriority = .none, labels: [String] = []
  ) {
    self.projectID = projectID
    self.title = title
    self.description = description
    self.status = status
    self.priority = priority
    self.labels = labels
  }

  /// The title as sent: trimmed and not empty.
  public var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
  public var canCreate: Bool { !trimmedTitle.isEmpty }
}

/// A comment the gateway took.
public struct NessaTaskCommentReceipt: Hashable, Sendable {
  public let entryID: String
  public let taskID: String
  public let atMs: Double
  public init(entryID: String, taskID: String, atMs: Double) {
    self.entryID = entryID
    self.taskID = taskID
    self.atMs = atMs
  }
}

/// Why the gateway refused a task request. Presentation words it for the person.
public struct NessaTaskRefusal: Error, Equatable, Sendable {
  public enum Reason: Equatable, Sendable {
    /// The task changed since the phone last read it.
    case stale
    /// The status cannot move that way.
    case statusMove
    case closed
    /// The outside tracker owns that field.
    case mirrored
    /// The person no longer has the task's project.
    case notPermitted
    case notFound
    /// The Mac could not read its tasks.
    case unavailable
    /// The Mac's gateway does not offer, or does not allow this phone, the method: it needs a
    /// newer Nessa.
    case unsupported
    /// The task is in a state this build does not know: the phone needs a newer Nessa.
    case phoneOutdated
    /// What was sent was not acceptable.
    case invalid
    /// No answer came.
    case unanswered
    case other
  }

  /// The gateway's issue error code, when it named one.
  public let code: String?
  public init(code: String?) { self.code = code }

  public static let unsupportedCodes: Set<String> = [
    "forbidden", "unadvertised_method", "method_not_found", "unknown_method",
  ]

  public var reason: Reason {
    switch code {
    case "issue_stale": .stale
    case "issue_status_move": .statusMove
    case "issue_closed": .closed
    case "issue_mirror_field": .mirrored
    case "issue_not_permitted": .notPermitted
    case "issue_not_found": .notFound
    case "issues_unavailable": .unavailable
    case "issue_unknown_status": .phoneOutdated
    case "invalid_request", "issue_invalid": .invalid
    case let code? where Self.unsupportedCodes.contains(code): .unsupported
    case nil: .unanswered
    default: .other
    }
  }
}
