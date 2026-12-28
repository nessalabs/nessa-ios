import Foundation
import NessaDesignSystem

/// The icons at the top of a project's page: its chats, its tasks inline (where its computer
/// offers tasks), and the rest of the project's work.
enum ProjectPageTab: String, CaseIterable, Hashable {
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
    case .threads: .chat
    case .tasks: .tasks
    case .files: .folder
    case .github: .pull
    case .artifacts: .artifact
    case .terminals: .terminal
    case .browser: .site
    case .handoffs: .handoff
    }
  }

  /// The tabs the row shows: Tasks only where the computer offers tasks.
  static func tabs(tasksAvailable: Bool) -> [ProjectPageTab] {
    tasksAvailable ? allCases : allCases.filter { $0 != .tasks }
  }

  /// The tab the page shows: the chosen one, except Tasks falls back to Threads once the
  /// computer offers no tasks.
  static func shown(_ selected: ProjectPageTab, tasksAvailable: Bool) -> ProjectPageTab {
    selected == .tasks && !tasksAvailable ? .threads : selected
  }

  /// Steps one tab forward (`direction > 0`, swipe left) or backward
  /// (`direction < 0`, swipe right) within the visible tabs, or returns `nil`
  /// at the ends.
  static func step(
    from current: ProjectPageTab, direction: Int, tasksAvailable: Bool
  ) -> ProjectPageTab? {
    let available = tabs(tasksAvailable: tasksAvailable)
    let resolved = shown(current, tasksAvailable: tasksAvailable)
    guard let index = available.firstIndex(of: resolved) else { return nil }
    let next = index + (direction > 0 ? 1 : -1)
    guard available.indices.contains(next) else { return nil }
    return available[next]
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
    let shown = ProjectPageTab.shown(
      chosen[item.id] ?? .threads, tasksAvailable: tasksAvailable(item.gateway))
    return shown == .tasks
  }
}
