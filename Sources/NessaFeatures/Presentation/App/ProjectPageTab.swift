import Foundation
import NessaDesignSystem

/// The icons at the top of a project's page: its chats, its tasks inline (where its computer
/// offers tasks), and the rest of the project's work.
enum ProjectPageTab: String, CaseIterable, Hashable, Sendable {
  case threads = "Chats"
  case tasks = "Tasks"
  case files = "Files"
  case github = "GitHub"
  case artifacts = "Artifacts"
  case terminals = "Terminal"
  case browser = "Browser"
  case handoffs = "Handoffs"

  var title: String { rawValue }

  var icon: NessaIconName {
    switch self {
    case .threads: .chats
    case .tasks: .tasks
    case .files: .folder
    case .github: .pull
    case .artifacts: .artifact
    case .terminals: .terminal
    case .browser: .site
    case .handoffs: .handoff
    }
  }

  /// Whether this tab is a non-chat project place that starts empty on a wide workspace
  /// instead of showing the coordinator chat beside its list.
  var isNonChatPlace: Bool {
    self != .threads
  }

  /// Copy shown in `NessaEmptyPlace` when nothing has been opened in this project place yet.
  var emptyPlaceTitle: String {
    switch self {
    case .threads: "Open a chat"
    case .tasks: "Open a task"
    case .files: "Open a file"
    case .github: "Open a pull request or issue"
    case .artifacts: "Open an artifact"
    case .terminals: "Open a terminal"
    case .browser: "Open a page"
    case .handoffs: "Open a handoff"
    }
  }

  /// The tabs the row shows: Tasks and the project's other work only where its computer offers
  /// them, and GitHub only where the project's folder is `linked` to a repository there.
  static func tabs(tasksAvailable: Bool, work: ProjectWork, linked: Bool = true)
    -> [ProjectPageTab]
  {
    allCases.filter {
      switch $0 {
      case .threads: true
      case .tasks: tasksAvailable
      case .files: work.files != nil
      case .github: work.github != nil && linked
      case .artifacts: work.artifacts != nil
      case .terminals: work.terminals != nil
      case .browser: work.browser != nil
      case .handoffs: work.handoffs != nil
      }
    }
  }

  /// A project's places: on the right edge of an opened Duo, in one row on a phone. Tasks and Artifacts
  /// live in top-level navigation tabs rather than inside each project.
  static func workspaceSideTabs(work: ProjectWork, linked: Bool = true) -> [ProjectPageTab] {
    let candidates: [ProjectPageTab] = [
      .threads, .files, .github, .terminals, .browser, .handoffs,
    ]
    return candidates.filter {
      switch $0 {
      case .threads: true
      case .files: work.files != nil
      case .github: work.github != nil && linked
      case .terminals: work.terminals != nil
      case .browser: work.browser != nil
      case .handoffs: work.handoffs != nil
      case .tasks, .artifacts: false
      }
    }
  }

  /// The tab the page shows: the chosen one, or Chats once the computer stops offering it.
  static func shown(_ selected: ProjectPageTab, of tabs: [ProjectPageTab]) -> ProjectPageTab {
    tabs.contains(selected) ? selected : .threads
  }
}

extension NessaRoute {
  /// Whether the top of `path` shows tasks, so every live computer's task feed is followed:
  /// a Tasks screen (list or detail), or a project's Threads page showing its Tasks tab.
  /// `chosen` holds each project page's chosen tab (Threads when absent); `tasksAvailable` says
  /// whether a computer offers tasks, without which a page shows Threads whatever was chosen.
  static func showsTasks(
    _ path: [NessaRoute], chosen: [GatewayItemID: ProjectPageTab],
    tasksAvailable: (GatewayID) -> Bool
  ) -> Bool {
    guard let top = path.last else { return false }
    if top.isTasksScreen { return true }
    guard case .projectThreads(let item) = top else { return false }
    return chosen[item.id] == .tasks && tasksAvailable(item.gateway)
  }
}
