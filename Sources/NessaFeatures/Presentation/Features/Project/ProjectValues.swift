import Foundation
import NessaDesignSystem

/// Tabs available inside a project screen.
///
/// On phone, a project opens on `.coordinator` with horizontal `NessaProjectTabs`.
/// On Duo, the coordinator is the first row of `.chats` and the right-edge
/// `NessaSideIcons` column offers `.chats` through `.handoffs`.
enum ProjectPlaceTab: String, CaseIterable, Hashable, Sendable {
  case coordinator = "Coordinator"
  case chats = "Chats"
  case files = "Files"
  case github = "GitHub"
  case terminal = "Terminal"
  case browser = "Browser"
  case handoffs = "Handoffs"

  var title: String { rawValue }

  var icon: NessaIconName {
    switch self {
    case .coordinator: .agents
    case .chats: .chat
    case .files: .folder
    case .github: .pull
    case .terminal: .terminal
    case .browser: .site
    case .handoffs: .handoff
    }
  }

  /// Empty-state copy shown when a non-chat project place has nothing open yet.
  var emptyPlaceTitle: String {
    switch self {
    case .coordinator: "Start the coordinator"
    case .chats: "No chats yet"
    case .files: "Open a file"
    case .github: "Open a pull request or issue"
    case .terminal: "Open a terminal"
    case .browser: "Open a page"
    case .handoffs: "Open a handoff"
    }
  }

  /// Tabs shown in `NessaProjectTabs` on phone. GitHub is hidden when the project has no repository.
  static func phoneTabs(hasRepository: Bool) -> [ProjectPlaceTab] {
    allCases.filter { tab in
      tab != .github || hasRepository
    }
  }

  /// Tabs shown in `NessaSideIcons` on Duo (coordinator is the first row of Chats).
  static func duoSideTabs(hasRepository: Bool) -> [ProjectPlaceTab] {
    allCases.filter { tab in
      guard tab != .coordinator else { return false }
      return tab != .github || hasRepository
    }
  }
}

/// Project chats partitioned into Coordinator, Needs you, Working, and Earlier.
struct ProjectChatGroups: Sendable, Equatable {
  static let initialGroupLimit = 5

  let coordinator: TodayChatRowValue?
  let needsYou: [TodayChatRowValue]
  let working: [TodayChatRowValue]
  let earlier: [TodayChatRowValue]

  init(
    coordinator: TodayChatRowValue? = nil,
    needsYou: [TodayChatRowValue] = [],
    working: [TodayChatRowValue] = [],
    earlier: [TodayChatRowValue] = []
  ) {
    self.coordinator = coordinator
    self.needsYou = needsYou
    self.working = working
    self.earlier = earlier
  }

  var isEmpty: Bool {
    coordinator == nil && needsYou.isEmpty && working.isEmpty && earlier.isEmpty
  }

  /// Pure grouping helper splitting project chats by state into Needs you, Working, and Earlier.
  static func build(
    coordinator: TodayChatRowValue?,
    chats: [TodayChatRowValue]
  ) -> ProjectChatGroups {
    var needsYou: [TodayChatRowValue] = []
    var working: [TodayChatRowValue] = []
    var earlier: [TodayChatRowValue] = []

    for chat in chats {
      if let coordinator, chat.id == coordinator.id {
        continue
      }
      switch chat.state {
      case .asks:
        needsYou.append(chat)
      case .working:
        working.append(chat)
      case .done, .quiet:
        earlier.append(chat)
      }
    }

    return ProjectChatGroups(
      coordinator: coordinator,
      needsYou: needsYou,
      working: working,
      earlier: earlier
    )
  }
}

/// Plain screen state for ``ProjectScreen``.
struct ProjectValues: Sendable, Equatable {
  let id: GatewayItemID
  let name: String
  let folder: String
  let hasRepository: Bool
  let selectedTab: ProjectPlaceTab
  let chatGroups: ProjectChatGroups
  let selectedChatID: GatewayItemID?

  init(
    id: GatewayItemID,
    name: String,
    folder: String = "",
    hasRepository: Bool = true,
    selectedTab: ProjectPlaceTab = .coordinator,
    chatGroups: ProjectChatGroups = ProjectChatGroups(),
    selectedChatID: GatewayItemID? = nil
  ) {
    self.id = id
    self.name = name
    self.folder = folder
    self.hasRepository = hasRepository
    self.selectedTab = selectedTab
    self.chatGroups = chatGroups
    self.selectedChatID = selectedChatID
  }
}

/// Callbacks passed from ``ProjectCoordinator`` into ``ProjectScreen``.
@MainActor
struct ProjectActions {
  let selectTab: (ProjectPlaceTab) -> Void
  let openChat: (GatewayItemID) -> Void
  let openCoordinator: () -> Void
  let openDetails: () -> Void
  let toggleExpand: () -> Void
  let back: (() -> Void)?

  init(
    selectTab: @escaping (ProjectPlaceTab) -> Void = { _ in },
    openChat: @escaping (GatewayItemID) -> Void = { _ in },
    openCoordinator: @escaping () -> Void = {},
    openDetails: @escaping () -> Void = {},
    toggleExpand: @escaping () -> Void = {},
    back: (() -> Void)? = nil
  ) {
    self.selectTab = selectTab
    self.openChat = openChat
    self.openCoordinator = openCoordinator
    self.openDetails = openDetails
    self.toggleExpand = toggleExpand
    self.back = back
  }
}
