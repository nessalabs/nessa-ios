/// Where the person is: the bottom tab in view, and the screens opened in each one. The only
/// place that changes a tab's path.
struct HomePaths: Equatable {
  var tab: NessaHomeTab = .chat
  private var chat: [NessaRoute] = []
  private var projects: [NessaRoute] = []

  subscript(_ tab: NessaHomeTab) -> [NessaRoute] {
    get { tab == .chat ? chat : projects }
    set { if tab == .chat { chat = newValue } else { projects = newValue } }
  }

  /// The path of the tab in view.
  var active: [NessaRoute] { self[tab] }
  /// Every screen open in either tab.
  var all: [NessaRoute] { chat + projects }

  /// Whether a screen open in either tab shows the chat `id`, or would once it is come back to.
  func holds(chat id: GatewayItemID) -> Bool { all.contains { $0.mayShow(chat: id) } }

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
