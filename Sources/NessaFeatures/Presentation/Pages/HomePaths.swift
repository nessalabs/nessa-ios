/// Where the person is: the bottom tab in view, and the screens opened in each one. The only
/// place that changes a tab's path.
struct HomePaths: Equatable {
  var tab: NessaHomeTab = .chat
  private var chat: [NessaRoute] = []
  private var projects: [NessaRoute] = []
  /// The chat each project's screen opened at, which only that screen knows where the project's
  /// computer names no coordinator.
  private var opened: [GatewayItemID: GatewayItemID] = [:]

  subscript(_ tab: NessaHomeTab) -> [NessaRoute] {
    get { tab == .chat ? chat : projects }
    set { if tab == .chat { chat = newValue } else { projects = newValue } }
  }

  /// The path of the tab in view.
  var active: [NessaRoute] { self[tab] }
  /// Every screen open in either tab.
  var all: [NessaRoute] { chat + projects }

  mutating func note(project: GatewayItemID, opensAt chat: GatewayItemID) {
    opened[project] = chat
  }
  /// The chat a route shows: its own, or the one a project opens at.
  func shownChat(of route: NessaRoute) -> GatewayItemID? {
    guard case .channel(let project) = route else { return route.conversationID }
    return opened[project.id]
      ?? project.value.coordinator.map { GatewayItemID(gateway: project.gateway, raw: $0) }
  }
  /// The chat a route keeps open: the one it shows, or the one an opened Duo has beside a
  /// project's list.
  func keptChat(of route: NessaRoute) -> GatewayItemID? {
    if case .projectThreads(let project) = route { return shownChat(of: .channel(project)) }
    return shownChat(of: route)
  }
  /// Whether a screen open in either tab shows the chat `id`, or would once it is come back to.
  func holds(chat id: GatewayItemID) -> Bool { all.contains { keptChat(of: $0) == id } }

  mutating func removeLast(in tab: NessaHomeTab) {
    if !self[tab].isEmpty { self[tab].removeLast() }
  }

  /// Puts `next` where `route` is, if `route` is still on top; nil takes it away.
  mutating func replaceTop(_ route: NessaRoute, with next: NessaRoute?, in tab: NessaHomeTab) {
    guard self[tab].last == route else { return }
    self[tab].removeLast()
    if let next { self[tab].append(next) }
  }

  mutating func prune(removing gateways: Set<GatewayID>) {
    chat = NessaRoute.pruning(chat, removing: gateways)
    projects = NessaRoute.pruning(projects, removing: gateways)
  }
}
