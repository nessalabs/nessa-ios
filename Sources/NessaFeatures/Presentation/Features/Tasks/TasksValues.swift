import Foundation
import NessaDesignSystem

/// Plain choice value for filter and form pickers.
struct TaskFilterChoice<ID: Hashable & Sendable>: Identifiable, Equatable, Sendable {
  let id: ID
  let title: String
}

/// Plain value rendered by a single task card in ``TasksScreen``.
struct TaskCardValue: Identifiable, Hashable, Sendable {
  let id: GatewayItemID
  let number: Int
  let title: String
  /// What the agent is doing right now, if active.
  let doing: String?
  let status: NessaTaskStatus
  let priority: NessaTaskPriority
  let projectID: GatewayItemID
  let projectName: String
  let agentName: String?
  /// Plan progress ring around the agent avatar; `nil` means nobody has started (empty neutral circle).
  let progress: NessaProgressRing.Mode?
  let updatedAtMs: Double
  let isSelected: Bool

  var reference: String {
    number > 0 ? "#\(number)" : "New"
  }

  var metadataSummary: String {
    var parts: [String] = []
    if priority != .none {
      parts.append(priority.displayTitle)
    }
    if !projectName.isEmpty {
      parts.append(projectName)
    }
    parts.append(reference)
    return parts.joined(separator: " · ")
  }
}

/// One foldable status group in ``TasksScreen``, with incremental page slicing.
struct TaskStatusGroupValue: Identifiable, Equatable, Sendable {
  let status: NessaTaskStatus
  let title: String
  let tasks: [TaskCardValue]
  let totalCount: Int
  let hasMore: Bool

  var id: NessaTaskStatus { status }
}

/// Multi-criteria filter state for the Tasks tab.
struct TaskFilterState: Equatable, Sendable {
  var projectID: GatewayItemID? = nil
  var agentName: String? = nil
  var priority: NessaTaskPriority? = nil
  var query: String = ""

  var isActive: Bool {
    projectID != nil || agentName != nil || priority != nil
      || !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var activeFilterCount: Int {
    var count = 0
    if projectID != nil { count += 1 }
    if agentName != nil { count += 1 }
    if priority != nil { count += 1 }
    return count
  }

  mutating func clearFilters() {
    projectID = nil
    agentName = nil
    priority = nil
  }
}

/// Available options for ``TaskFilterSheet``.
struct TaskFilterOptions: Equatable, Sendable {
  let projects: [TaskFilterChoice<GatewayItemID>]
  let agents: [String]
  let priorities: [NessaTaskPriority]

  static let empty = TaskFilterOptions(projects: [], agents: [], priorities: [])
}

/// Pure grouping and filtering logic for Tasks (unit-tested in `TasksArtifactsValuesTests`).
enum TasksFeedBuilder {
  /// Display order of status groups on the Tasks tab.
  static let statusOrder: [NessaTaskStatus] = [
    .working, .review, .todo, .backlog, .done, .canceled,
  ]

  static func filter(_ tasks: [TaskCardValue], using state: TaskFilterState) -> [TaskCardValue] {
    let trimmedQuery = state.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return tasks.filter { task in
      if let projectID = state.projectID, task.projectID != projectID {
        return false
      }
      if let agentName = state.agentName {
        guard let taskAgent = task.agentName,
          taskAgent.caseInsensitiveCompare(agentName) == .orderedSame
        else { return false }
      }
      if let priority = state.priority, task.priority != priority {
        return false
      }
      if !trimmedQuery.isEmpty {
        let matchesTitle = task.title.lowercased().contains(trimmedQuery)
        let matchesDoing = task.doing?.lowercased().contains(trimmedQuery) ?? false
        let matchesProject = task.projectName.lowercased().contains(trimmedQuery)
        let matchesReference = task.reference.lowercased().contains(trimmedQuery)
        let matchesAgent = task.agentName?.lowercased().contains(trimmedQuery) ?? false
        if !(matchesTitle || matchesDoing || matchesProject || matchesReference || matchesAgent) {
          return false
        }
      }
      return true
    }
  }

  /// Groups filtered tasks by status in canonical order, sorting each group by priority then
  /// recency, and slicing each group to its incremental page limit.
  static func groupByStatus(
    _ tasks: [TaskCardValue],
    pageLimits: [NessaTaskStatus: Int] = [:],
    defaultPageSize: Int = 20
  ) -> [TaskStatusGroupValue] {
    let bucketed = Dictionary(grouping: tasks, by: \.status)
    return statusOrder.compactMap { status in
      guard var items = bucketed[status], !items.isEmpty else { return nil }
      items.sort { lhs, rhs in
        if lhs.priority.sortRank != rhs.priority.sortRank {
          return lhs.priority.sortRank < rhs.priority.sortRank
        }
        if lhs.updatedAtMs != rhs.updatedAtMs {
          return lhs.updatedAtMs > rhs.updatedAtMs
        }
        return lhs.number > rhs.number
      }
      let limit = max(pageLimits[status] ?? defaultPageSize, 1)
      let visible = Array(items.prefix(limit))
      return TaskStatusGroupValue(
        status: status,
        title: status.displayTitle,
        tasks: visible,
        totalCount: items.count,
        hasMore: items.count > visible.count
      )
    }
  }

  /// Extracts sorted unique filter options from the unfiltered task set.
  static func filterOptions(from tasks: [TaskCardValue]) -> TaskFilterOptions {
    var seenProjects: [GatewayItemID: String] = [:]
    var agentsSet = Set<String>()
    var prioritiesSet = Set<NessaTaskPriority>()

    for task in tasks {
      if seenProjects[task.projectID] == nil {
        seenProjects[task.projectID] = task.projectName
      }
      if let agent = task.agentName, !agent.isEmpty {
        agentsSet.insert(agent)
      }
      prioritiesSet.insert(task.priority)
    }

    let projects = seenProjects
      .map { TaskFilterChoice(id: $0.key, title: $0.value) }
      .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    let agents = agentsSet.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    let priorities = NessaTaskPriority.menuOrder.filter { prioritiesSet.contains($0) }
    return TaskFilterOptions(projects: projects, agents: agents, priorities: priorities)
  }
}

/// Plain activity row for ``TaskDetailScreen``.
struct TaskActivityValue: Identifiable, Equatable, Sendable {
  let id: String
  let author: String
  let body: String
  let age: String
}

/// Plain values rendered by ``TaskDetailScreen``.
struct TaskDetailValue: Equatable, Sendable {
  let id: GatewayItemID
  let number: Int
  let title: String
  let description: String
  let status: NessaTaskStatus
  let priority: NessaTaskPriority
  let projectName: String
  let computerName: String?
  let agentName: String?
  let leadChatID: String?
  let canChangeStatus: Bool
  let canChangePriority: Bool
  let canComment: Bool
  let activity: [TaskActivityValue]

  var referenceTitle: String {
    number > 0 ? "Task #\(number)" : "New task"
  }

  var subtitle: String {
    [projectName, computerName].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
  }
}

/// Plain draft state for ``NewTaskScreen``.
struct NewTaskFormValue: Equatable, Sendable {
  var title: String = ""
  var description: String = ""
  var projectID: GatewayItemID? = nil
  var status: NessaTaskStatus = .todo
  var priority: NessaTaskPriority = .none
  var projects: [TaskFilterChoice<GatewayItemID>] = []

  var canSubmit: Bool {
    !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && projectID != nil
  }
}

extension NessaTaskStatus {
  var displayTitle: String {
    switch self {
    case .working: "Working"
    case .review: "In review"
    case .todo: "To do"
    case .backlog: "Backlog"
    case .done: "Done"
    case .canceled: "Canceled"
    }
  }
}

extension NessaTaskPriority {
  var displayTitle: String {
    switch self {
    case .urgent: "Urgent"
    case .high: "High"
    case .medium: "Medium"
    case .low: "Low"
    case .none: "No priority"
    }
  }

  var sortRank: Int {
    switch self {
    case .urgent: 0
    case .high: 1
    case .medium: 2
    case .low: 3
    case .none: 4
    }
  }
}
