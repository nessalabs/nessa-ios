import Foundation
import NessaDesignSystem

/// Plain value representing one project row in ``ProjectsScreen``.
struct ProjectRowValue: Identifiable, Sendable, Equatable {
  static let maxStackedAvatars = 3
  static let expandedAgentLimit = 5

  let id: GatewayItemID
  let name: String
  let detail: String
  let age: String?
  let workingAgents: [TodayChatRowValue]
  let isSelected: Bool
  /// It stands in the sidebar too.
  let isPinned: Bool

  init(
    id: GatewayItemID,
    name: String,
    detail: String,
    age: String? = nil,
    workingAgents: [TodayChatRowValue] = [],
    isSelected: Bool = false,
    isPinned: Bool = false
  ) {
    self.id = id
    self.name = name
    self.detail = detail
    self.age = age
    self.workingAgents = workingAgents
    self.isSelected = isSelected
    self.isPinned = isPinned
  }

  /// How many of its agents work, and how many wait for an answer; empty while none does.
  static func summary(of agents: [TodayChatRowValue]) -> String {
    let asking = agents.filter { $0.state == .asks }.count
    let working = agents.filter {
      if case .working = $0.state { true } else { false }
    }.count
    var parts: [String] = []
    if working > 0 { parts.append("\(working) working") }
    if asking > 0 { parts.append(asking == 1 ? "1 question" : "\(asking) questions") }
    return parts.joined(separator: ", ")
  }

  var avatarStackItems: [NessaAvatarStack.Item] {
    workingAgents.map(\.avatarStackItem)
  }

  var overflowCount: Int {
    max(workingAgents.count - Self.maxStackedAvatars, 0)
  }

  var overflowLabel: String? {
    overflowCount > 0 ? "+\(overflowCount)" : nil
  }

  var previewAgents: [TodayChatRowValue] {
    Array(workingAgents.prefix(Self.expandedAgentLimit))
  }

  var showsAllLink: Bool {
    workingAgents.count > Self.expandedAgentLimit
  }

  var showAllLabel: String {
    "Show all \(workingAgents.count)"
  }
}

/// Optional computer-grouped section of projects.
struct ProjectsGroupValue: Identifiable, Sendable, Equatable {
  let id: String
  let title: String?
  let projects: [ProjectRowValue]

  init(id: String, title: String? = nil, projects: [ProjectRowValue]) {
    self.id = id
    self.title = title
    self.projects = projects
  }
}

/// Plain screen state for ``ProjectsScreen``.
struct ProjectsValues: Sendable, Equatable {
  static let unassignedInitialLimit = 5

  let groups: [ProjectsGroupValue]
  let unassignedChats: [TodayChatRowValue]

  init(
    groups: [ProjectsGroupValue] = [],
    unassignedChats: [TodayChatRowValue] = []
  ) {
    self.groups = groups
    self.unassignedChats = unassignedChats
  }

  var isEmpty: Bool {
    groups.allSatisfy(\.projects.isEmpty) && unassignedChats.isEmpty
  }
}

/// Callbacks passed from ``ProjectsCoordinator`` into ``ProjectsScreen``.
@MainActor
struct ProjectsActions {
  let openProject: (GatewayItemID) -> Void
  let openProjectChats: (GatewayItemID) -> Void
  let openChat: (GatewayItemID) -> Void
  let openSearch: () -> Void
  let togglePin: (GatewayItemID) -> Void
  let refresh: () async -> Void

  init(
    openProject: @escaping (GatewayItemID) -> Void = { _ in },
    openProjectChats: @escaping (GatewayItemID) -> Void = { _ in },
    openChat: @escaping (GatewayItemID) -> Void = { _ in },
    openSearch: @escaping () -> Void = {},
    togglePin: @escaping (GatewayItemID) -> Void = { _ in },
    refresh: @escaping () async -> Void = {}
  ) {
    self.openProject = openProject
    self.openProjectChats = openProjectChats
    self.openChat = openChat
    self.openSearch = openSearch
    self.togglePin = togglePin
    self.refresh = refresh
  }
}
