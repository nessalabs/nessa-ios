import NessaDesignSystem

/// Top-level persistent tabs for the app shell.
enum NessaHomeTab: String, CaseIterable, Hashable, Sendable {
  case today
  case projects
  case tasks
  case artifacts

  var title: String {
    switch self {
    case .today: "Today"
    case .projects: "Projects"
    case .tasks: "Tasks"
    case .artifacts: "Artifacts"
    }
  }

  var icon: NessaIconName {
    switch self {
    case .today: .today
    case .projects: .folder
    case .tasks: .tasks
    case .artifacts: .artifact
    }
  }
}

/// Where the person is: the active tab, the navigation path in each of the four tabs, and the
/// last opened detail per project place on wide workspaces. The only place that mutates a tab's
/// path.
struct HomePaths: Equatable {
  /// Identifies one place inside one project (e.g., API's Files or API's GitHub).
  struct PlaceKey: Hashable, Sendable {
    let project: GatewayItemID
    let tab: ProjectPageTab
  }

  var tab: NessaHomeTab = .today
  private var today: [NessaRoute] = []
  private var projects: [NessaRoute] = []
  private var tasks: [NessaRoute] = []
  private var artifacts: [NessaRoute] = []

  /// The chat each project's screen opened at, which only that screen knows where the project's
  /// computer names no coordinator.
  private var opened: [GatewayItemID: GatewayItemID] = [:]

  /// The last detail route opened inside each `(project, place)` on a wide workspace.
  private var lastOpened: [PlaceKey: NessaRoute] = [:]

  subscript(_ tab: NessaHomeTab) -> [NessaRoute] {
    get {
      switch tab {
      case .today: today
      case .projects: projects
      case .tasks: tasks
      case .artifacts: artifacts
      }
    }
    set {
      switch tab {
      case .today: today = newValue
      case .projects: projects = newValue
      case .tasks: tasks = newValue
      case .artifacts: artifacts = newValue
      }
    }
  }

  /// The path of the tab in view.
  var active: [NessaRoute] { self[tab] }

  /// Every screen open across all four tabs.
  var all: [NessaRoute] { today + projects + tasks + artifacts }

  /// Every screen that stays as it was left since `old`: those open, and those a project's places
  /// would open at again. On a phone Back leaves that memory for an opened Duo, but not the screen.
  func kept(since old: HomePaths, wide: Bool) -> [NessaRoute] {
    let left = wide ? [] : Set(old.all).subtracting(all)
    return all + lastOpened.values.filter { !left.contains($0) }
  }

  /// Selects `next`: reselecting the active tab pops back to its root; switching tabs preserves
  /// each tab's stack.
  mutating func select(tab next: NessaHomeTab) {
    if next == tab {
      if !self[next].isEmpty { self[next] = [] }
    } else {
      tab = next
    }
  }

  mutating func note(project: GatewayItemID, opensAt chat: GatewayItemID) {
    opened[project] = chat
  }

  /// Remembers (or clears when `nil`) the last opened detail route for one project place.
  mutating func remember(_ route: NessaRoute?, for project: GatewayItemID, tab: ProjectPageTab) {
    let key = PlaceKey(project: project, tab: tab)
    if let route {
      lastOpened[key] = route
    } else {
      lastOpened.removeValue(forKey: key)
    }
  }

  /// The last opened detail route for `project` in `tab`, or `nil` when nothing has been opened.
  func remembered(for project: GatewayItemID, tab: ProjectPageTab) -> NessaRoute? {
    lastOpened[PlaceKey(project: project, tab: tab)]
  }

  /// The chat a route shows: its own, or the one a project opens at.
  func shownChat(of route: NessaRoute) -> GatewayItemID? {
    guard case .channel(let project) = route else { return route.conversationID }
    return opened[project.id]
      ?? project.value.coordinator.map { GatewayItemID(gateway: project.gateway, raw: $0) }
  }

  /// The chat a route keeps open: the one it shows, or the one an opened Duo has beside a
  /// project's Chats list. Non-chat project places do not force-hold the coordinator chat.
  func keptChat(
    of route: NessaRoute, projectTabs: [GatewayItemID: ProjectPageTab] = [:]
  ) -> GatewayItemID? {
    if case .projectThreads(let project) = route {
      let activeTab = projectTabs[project.id] ?? .threads
      if activeTab == .threads {
        if let saved = remembered(for: project.id, tab: .threads) {
          return shownChat(of: saved)
        }
        return shownChat(of: .channel(project))
      }
      return remembered(for: project.id, tab: activeTab).flatMap(shownChat(of:))
    }
    return shownChat(of: route)
  }

  /// Whether a screen open in any tab shows the chat `id`, or would once it is come back to.
  func holds(
    chat id: GatewayItemID, projectTabs: [GatewayItemID: ProjectPageTab] = [:]
  ) -> Bool {
    all.contains { keptChat(of: $0, projectTabs: projectTabs) == id }
  }

  /// Goes back from the chat `id` and all that was opened from it, in every tab, and no
  /// project's place opens at it again.
  mutating func leave(chat id: GatewayItemID) {
    for tab in NessaHomeTab.allCases {
      if let index = self[tab].firstIndex(where: { $0.isAbout(chat: id) }) {
        self[tab].removeSubrange(index...)
      }
    }
    lastOpened = lastOpened.filter { !$0.value.isAbout(chat: id) }
  }

  mutating func removeLast(in tab: NessaHomeTab) {
    if !self[tab].isEmpty { self[tab].removeLast() }
  }

  /// Puts `next` where `route` is, if `route` is still on top; nil takes it away.
  mutating func replaceTop(_ route: NessaRoute, with next: NessaRoute?, in tab: NessaHomeTab) {
    guard self[tab].last == route else { return }
    self[tab].removeLast()
    if let next { self[tab].append(next) }
  }

  /// Removes routes and remembered per-place state belonging to `gateways` across all four tabs.
  mutating func prune(removing gateways: Set<GatewayID>) {
    guard !gateways.isEmpty else { return }
    today = NessaRoute.pruning(today, removing: gateways)
    projects = NessaRoute.pruning(projects, removing: gateways)
    tasks = NessaRoute.pruning(tasks, removing: gateways)
    artifacts = NessaRoute.pruning(artifacts, removing: gateways)
    opened = opened.filter { !gateways.contains($0.key.gateway) && !gateways.contains($0.value.gateway) }
    lastOpened = lastOpened.filter { key, route in
      if gateways.contains(key.project.gateway) { return false }
      if let owner = route.gatewayID, gateways.contains(owner) { return false }
      return true
    }
  }
}
