import Foundation

/// The phone's task use cases over the connected gateway's tasks.
public struct TasksService: Sendable {
  private let gateway: any NessaTaskGateway
  public init(gateway: any NessaTaskGateway) { self.gateway = gateway }

  /// The gateway's limits on what the phone sends, in UTF-8 bytes as its schema counts them.
  public static let titleLimit = 256
  public static let textLimit = 16_384

  /// What the connection lets the phone do with tasks.
  public func abilities() async -> NessaTaskAbilities { await gateway.taskAbilities() }

  /// The longest start of `text` that fits in `bytes` UTF-8 bytes, cut between characters.
  public static func prefix(_ text: String, bytes: Int) -> String {
    guard text.utf8.count > bytes else { return text }
    var used = 0
    var end = text.startIndex
    for index in text.indices {
      let next = text.index(after: index)
      let size = text[index..<next].utf8.count
      guard used + size <= bytes else { break }
      used += size
      end = next
    }
    return String(text[..<end])
  }

  public func follow(projectID: String?) async throws -> NessaTaskFeed {
    try await gateway.followTasks(in: projectID)
  }

  public func read(_ id: String) async throws -> NessaTaskDetail {
    try await gateway.readTask(id)
  }

  /// Opens the task. A task opens in To do, so one meant for the backlog is parked once made;
  /// if parking fails the task stays made, in To do.
  public func create(_ draft: NessaTaskDraft) async throws -> NessaTask {
    var draft = draft
    draft.title = Self.prefix(draft.trimmedTitle, bytes: Self.titleLimit)
    draft.description = Self.prefix(draft.description, bytes: Self.textLimit)
    guard draft.canCreate else { throw NessaTaskRefusal(code: "invalid_request") }
    let made = try await gateway.createTask(draft)
    guard draft.status == .backlog, made.status == .todo else { return made }
    return (try? await gateway.moveTask(made, by: .setStatus(.park))) ?? made
  }

  /// Moves `task` to `status`, or refuses a move the phone cannot make.
  public func move(_ task: NessaTask, to status: NessaTaskStatus) async throws -> NessaTask {
    guard let move = NessaTaskMove.between(task.status, status) else {
      throw NessaTaskRefusal(code: "issue_status_move")
    }
    return try await gateway.moveTask(task, by: move)
  }

  public func setPriority(_ priority: NessaTaskPriority, of task: NessaTask) async throws
    -> NessaTask
  {
    try await gateway.setPriority(priority, of: task)
  }

  public func comment(_ body: String, on taskID: String) async throws -> NessaTaskCommentReceipt {
    let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, text.utf8.count <= Self.textLimit else {
      throw NessaTaskRefusal(code: "invalid_request")
    }
    return try await gateway.comment(text, on: taskID)
  }
}
