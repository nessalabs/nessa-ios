import Foundation

/// What an opened iPhone Duo (or any window as wide and tall) shows for one navigation path: a
/// list beside the thing opened from it. The path itself stays the phone's, so folding the phone
/// keeps the person where they were.
struct WorkspaceColumns: Equatable {
  /// The path up to and including the list; something opened from the list goes after it. Empty
  /// where one screen takes the whole width.
  private(set) var list: [NessaRoute] = []
  /// The thing beside the list; `nil` shows the place's empty state (when `list` is non-empty)
  /// or Home (when `list` is empty).
  private(set) var detail: NessaRoute?
  /// The path one step back from the detail, and from the list; nil where that leads nowhere new.
  private(set) var detailBack: [NessaRoute]?
  private(set) var listBack: [NessaRoute]?

  /// Projects a single navigation `path` into list and detail columns.
  ///
  /// - Parameters:
  ///   - path: Active tab's navigation stack.
  ///   - projectTab: Active `ProjectPageTab` for a project (defaults to `.threads`).
  ///   - remembered: Last opened detail route for `(projectID, tab)`, or `nil` when none.
  ///   - project: Resolves the project a chat belongs to, whose list then stands beside the chat.
  init(
    _ path: [NessaRoute],
    projectTab: (GatewayItemID) -> ProjectPageTab = { _ in .threads },
    remembered: (GatewayItemID, ProjectPageTab) -> NessaRoute? = { _, _ in nil },
    project: (GatewayItemID) -> GatewayItem<NessaChannel>?
  ) {
    guard let top = path.last else { return }
    guard let index = path.lastIndex(where: \.isList) else {
      detail = top
      detailBack = path.count > 1 ? Array(path.dropLast()) : nil
      if let project = path.compactMap({ $0.project(of: project) }).first {
        list = [.projectThreads(project)]
      }
      return
    }
    list = Array(path[...index])
    if index < path.count - 1 {
      detail = top
      detailBack = path.count - index > 2 ? Array(path.dropLast()) : nil
    } else if case .projectThreads(let item) = top {
      let activeTab = projectTab(item.id)
      if activeTab.isNonChatPlace {
        // Non-chat project places (Files, GitHub, Terminal, Browser, Handoffs) start empty
        // rather than forcing the coordinator chat beside the list, and restore the last
        // opened item when the person returns.
        detail = remembered(item.id, activeTab)
        return
      }
      detail =
        remembered(item.id, .threads)
        ?? path[..<index].last { !$0.isList }
        ?? .channel(item)
      return
    } else {
      // A list just opened stands beside what it was opened from: a chat beside its changes.
      // Any other list takes the width until a row is chosen.
      detail = path[..<index].last { !$0.isList }
      if detail == nil {
        detail = top
        list = []
        detailBack = path.count > 1 ? Array(path.dropLast()) : nil
        return
      }
    }
    if case .projectThreads = path[index] { return }
    listBack = index > 0 ? Array(path[..<index]) : nil
  }
}

extension NessaRoute {
  /// Whether the screen is a list that things open from, beside which an opened Duo shows them.
  var isList: Bool {
    switch self {
    case .projectThreads, .decisions, .agents, .tasks, .settings, .archived, .linkedChats: true
    case .place(let place, _): place.column == .list
    default: false
    }
  }

  fileprivate func project(
    of chat: (GatewayItemID) -> GatewayItem<NessaChannel>?
  ) -> GatewayItem<NessaChannel>? {
    switch self {
    case .channel(let project): project
    case .chat(let id, _, _): chat(id)
    default: nil
    }
  }
}
