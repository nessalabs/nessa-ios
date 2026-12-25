import Foundation

/// A live list of tasks: what the gateway held when it opened, then every change after it in
/// order. The stream ends with the connection; ending it stops the follow.
public struct NessaTaskFeed: Sendable {
  public let snapshot: [NessaTask]
  public let changes: AsyncThrowingStream<NessaTaskUpdate, Error>
  public init(snapshot: [NessaTask], changes: AsyncThrowingStream<NessaTaskUpdate, Error>) {
    self.snapshot = snapshot
    self.changes = changes
  }
}

/// One step of a live list: everything the gateway holds, or the tasks that changed.
public enum NessaTaskUpdate: Equatable, Sendable {
  case whole([NessaTask])
  case changed([NessaTask])
}

/// What the connected gateway lets the phone do with tasks: the session advertises each method
/// on its own, and an older Mac advertises none of them.
public struct NessaTaskAbilities: OptionSet, Hashable, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
  /// Read the list and follow its changes.
  public static let follow = NessaTaskAbilities(rawValue: 1 << 0)
  /// Read one task whole: its description and timeline.
  public static let read = NessaTaskAbilities(rawValue: 1 << 1)
  public static let create = NessaTaskAbilities(rawValue: 1 << 2)
  /// Close, cancel, reopen, park and unpark.
  public static let setStatus = NessaTaskAbilities(rawValue: 1 << 3)
  /// Release the lead, which sends work in progress back to To do.
  public static let releaseLead = NessaTaskAbilities(rawValue: 1 << 4)
  public static let setPriority = NessaTaskAbilities(rawValue: 1 << 5)
  public static let comment = NessaTaskAbilities(rawValue: 1 << 6)
  public static let all: NessaTaskAbilities = [
    .follow, .read, .create, .setStatus, .releaseLead, .setPriority, .comment,
  ]

  /// Whether `move` can be made.
  public func allows(_ move: NessaTaskMove) -> Bool {
    switch move {
    case .setStatus: contains(.setStatus)
    case .releaseLead: contains(.releaseLead)
    }
  }
}

/// The gateway's tasks (its `issue.*` methods), as the phone reads and changes them.
public protocol NessaTaskGateway: Sendable {
  /// What the current connection advertises; nothing while disconnected.
  func taskAbilities() async -> NessaTaskAbilities
  /// Follows one project's tasks, or every project's when `projectID` is nil.
  func followTasks(in projectID: String?) async throws -> NessaTaskFeed
  func readTask(_ id: String) async throws -> NessaTaskDetail
  func createTask(_ draft: NessaTaskDraft) async throws -> NessaTask
  func moveTask(_ task: NessaTask, by move: NessaTaskMove) async throws -> NessaTask
  func setPriority(_ priority: NessaTaskPriority, of task: NessaTask) async throws -> NessaTask
  func comment(_ body: String, on taskID: String) async throws -> NessaTaskCommentReceipt
}
