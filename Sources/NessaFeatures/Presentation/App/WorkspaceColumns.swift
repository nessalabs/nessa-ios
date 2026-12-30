import Foundation
import NessaDesignSystem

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
  /// The tab's own page is the list, and things open from it with nothing before them.
  private(set) var showsRoot = false
  /// What the detail's own screens open goes after this, where the path doesn't name the detail
  /// itself: a project's coordinator, or what one of its places was left at.
  private(set) var detailBase: [NessaRoute]?
  /// The list is the changes at the page of their guide.
  private(set) var readsGuide = false

  /// Projects a single navigation `path` into list and detail columns.
  ///
  /// - Parameters:
  ///   - path: Active tab's navigation stack.
  ///   - rooted: Whether the tab's own page stands as the list wherever the path names none.
  ///   - opensAt: What stands beside the tab's own page until something is opened from it.
  ///   - projectTab: Active `ProjectPageTab` for a project (defaults to `.threads`).
  ///   - remembered: Last opened detail route for `(projectID, tab)`, or `nil` when none.
  ///   - project: Resolves the project a chat belongs to, whose list then stands beside the chat.
  init(
    _ path: [NessaRoute],
    rooted: Bool = false,
    opensAt: NessaRoute? = nil,
    projectTab: (GatewayItemID) -> ProjectPageTab = { _ in .threads },
    remembered: (GatewayItemID, ProjectPageTab) -> NessaRoute? = { _, _ in nil },
    project: (GatewayItemID) -> GatewayItem<NessaChannel>?
  ) {
    guard let top = path.last else {
      showsRoot = rooted
      if rooted, let opensAt {
        detail = opensAt
        // What it opens takes its place, as if opened from the tab's own page.
        detailBase = []
      }
      return
    }
    if rooted, !path.contains(where: \.isList) || path.count == 1 && !top.standsAlone {
      showsRoot = true
      detail = top
      detailBack = path.count > 1 ? Array(path.dropLast()) : nil
      return
    }
    // Whatever is opened under Settings stands beside them.
    guard let index = path.lastIndex(of: .settings) ?? path.lastIndex(where: \.isList) else {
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
      if case .place(.changeGuide, _) = path[index + 1] { readsGuide = true }
    } else if case .projectThreads(let item) = top {
      let activeTab = projectTab(item.id)
      if activeTab.isNonChatPlace {
        // Non-chat project places (Files, GitHub, Terminal, Browser, Handoffs) start empty
        // rather than forcing the coordinator chat beside the list, and restore the last
        // opened item when the person returns.
        detail = remembered(item.id, activeTab)
        detailBase = detail.map { list + [$0] }
        return
      }
      detail =
        remembered(item.id, .threads)
        ?? path[..<index].last { !$0.isList }
        // Chats outside any project have no coordinator to open at.
        ?? (item.value.channelId == NessaChannel.defaultID ? nil : .channel(item))
      detailBase = detail.map { list + [$0] }
      return
    } else if case .settings = top {
      detail = .appearance
      detailBase = list + [.appearance]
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
    // Settings hide the sidebar, so they always lead back themselves.
    listBack = index > 0 || rooted || path[index] == .settings ? Array(path[..<index]) : nil
  }
}

extension WorkspaceColumns {
  /// The guide's words are read together with its code, so both have the same room.
  var listRoom: NessaWorkspaceLayout.ListRoom {
    if detail == nil { return .window }
    return readsGuide ? .shared : .narrow
  }

  /// Settings take the whole window: neither the sidebar nor a project's places stand beside
  /// them.
  var fillsWindow: Bool { list.last == .settings }

  /// The project the list is in, itself its list or opened from it: a chat's changes are.
  var project: GatewayItem<NessaChannel>? {
    for case .projectThreads(let item) in list.reversed() { return item }
    return nil
  }
}

extension NessaRoute {
  /// Whether the list opens by itself, without the tab's own page as the list beside it.
  fileprivate var standsAlone: Bool {
    switch self {
    case .settings, .projectThreads: true
    default: false
    }
  }

  /// Whether the screen is a list that things open from, beside which an opened Duo shows them.
  var isList: Bool {
    switch self {
    case .projectThreads, .decisions, .agents, .settings, .archived, .linkedChats: true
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
