import Foundation

/// The tabs at the top of a project's Threads page: its threads, and (where its computer offers
/// tasks) its tasks inline.
enum ProjectPageTab: String, CaseIterable, Hashable {
  case threads = "Threads"
  case tasks = "Tasks"

  var title: String { rawValue }

  /// The tabs the strip shows: none at all where the computer offers no tasks, since a strip
  /// with only Threads in it would choose nothing.
  static func tabs(tasksAvailable: Bool) -> [ProjectPageTab] {
    tasksAvailable ? allCases : []
  }

  /// The tab the page shows: the chosen one, except Tasks falls back to Threads once the
  /// computer offers no tasks.
  static func shown(_ selected: ProjectPageTab, tasksAvailable: Bool) -> ProjectPageTab {
    selected == .tasks && !tasksAvailable ? .threads : selected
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
