import SwiftUI

/// Navigation destinations in `NessaMessagesView`'s `NavigationStack`.
///
/// Every destination that reads one gateway's store (a conversation, channel, project,
/// decision, task, a Mac's task list, or its archived chats) carries that gateway, so it always
/// resolves to its owning per-gateway store and never shows another Mac's content when the
/// current Mac changes underneath it.
enum NessaRoute: Hashable {
  /// `inPlace`: a chat just started from Home or the sidebar's New chat, which takes Home's
  /// place where it stands instead of sliding in over it (see `opensInPlace`).
  case chat(id: GatewayItemID, focusComposer: Bool, inPlace: Bool = false)
  /// One project: its coordinator chat.
  case channel(GatewayItem<NessaChannel>)
  /// Every thread in one project.
  case projectThreads(GatewayItem<NessaChannel>)
  /// Pending decisions waiting on the person.
  case decisions
  /// The decision pager opened on one decision, its queue limited to `project` when set.
  case decision(id: GatewayItemID, project: GatewayItemID?)
  /// Every agent at a glance.
  case agents
  /// Tasks across all filtered computers (`nil`), or one gateway's project (`GatewayItemID`).
  case tasks(project: GatewayItemID?)
  case task(GatewayItemID)
  /// A place in one computer's work: changes, a file, a pull request, a terminal and the rest.
  case place(ProjectPlace, on: GatewayID)
  /// The person's settings, and the pages under them.
  case settings
  case account
  case organization
  case devices
  case macDetail(UUID)
  case alerts
  case about
  /// One gateway's chats archived from Agents.
  case archived(GatewayID)
  /// The chats an approved Mac shares, and one of them, read-only.
  case linkedChats(UUID)
  case linkedChat(UUID, String)

  /// `path` with the chat `id` on top: gone back to where it is already open, else opened.
  static func opening(chat id: GatewayItemID, in path: [NessaRoute]) -> [NessaRoute] {
    if let index = path.lastIndex(where: { $0.conversationID == id }) {
      return Array(path[...index])
    }
    return path + [.chat(id: id, focusComposer: false)]
  }

  var conversationID: GatewayItemID? {
    if case .chat(let id, _, _) = self { return id }
    return nil
  }

  /// The chat this route shows: its own, or the one a project opens at.
  var shownChat: GatewayItemID? {
    if case .channel(let project) = self {
      return project.value.coordinator.map { GatewayItemID(gateway: project.gateway, raw: $0) }
    }
    return conversationID
  }

  /// The chat this route keeps open: the one it shows, or the one a project's list has beside it.
  var keptChat: GatewayItemID? {
    if case .projectThreads(let project) = self { return NessaRoute.channel(project).shownChat }
    return shownChat
  }

  /// Whether the chat `id` can be on this screen, or beside it on an opened Duo. A project whose
  /// computer names no coordinator shows one of its chats, which only its screen knows.
  func mayShow(chat id: GatewayItemID) -> Bool {
    switch self {
    case .channel(let project), .projectThreads(let project):
      guard project.gateway == id.gateway else { return false }
      return project.value.coordinatorConversationId == nil || project.value.coordinator == id.raw
    default: return shownChat == id
    }
  }

  var taskID: GatewayItemID? {
    if case .task(let id) = self { return id }
    return nil
  }

  var place: ProjectPlace? {
    if case .place(let place, _) = self { return place }
    return nil
  }

  /// Whether this route shows a Tasks screen (list or task detail), during which every live
  /// computer's task feed is followed.
  var isTasksScreen: Bool {
    switch self {
    case .tasks, .task:
      return true
    default:
      return false
    }
  }

  /// The gateway this route belongs to, or `nil` for cross-Mac or app-level screens.
  var gatewayID: GatewayID? {
    switch self {
    case .chat(let id, _, _):
      return id.gateway
    case .channel(let item), .projectThreads(let item):
      return item.gateway
    case .decision(let id, _):
      return id.gateway
    case .tasks(let project):
      return project?.gateway
    case .archived(let gateway):
      return gateway
    case .task(let id):
      return id.gateway
    case .place(_, let gateway):
      return gateway
    case .decisions, .agents, .settings, .account, .organization, .devices,
      .macDetail, .alerts, .about, .linkedChats, .linkedChat:
      return nil
    }
  }

  /// Removes only routes belonging to `gateways`, preserving cross-Mac screens and routes
  /// belonging to any other Mac.
  static func pruning(_ path: [NessaRoute], removing gateways: Set<GatewayID>) -> [NessaRoute] {
    guard !gateways.isEmpty else { return path }
    return path.filter { route in
      guard let owner = route.gatewayID else { return true }
      return !gateways.contains(owner)
    }
  }

  /// Whether moving from `old` to `new` puts the keyboard away: every route change does,
  /// except one that lands on a chat opened to type in, whose composer takes the keyboard
  /// itself. Not dismissing there keeps that focus from racing a dismissal.
  static func dismissesKeyboard(from old: [NessaRoute], to new: [NessaRoute]) -> Bool {
    guard old != new else { return false }
    if case .chat(_, focusComposer: true, _) = new.last { return false }
    return true
  }

  /// Whether moving from `old` to `new` shows without the stack's slide: only when Home turns
  /// into a chat it just started, so the composer stays where it was and the chat appears
  /// under it. Every other push, pop or switch keeps the system's motion.
  static func opensInPlace(from old: [NessaRoute], to new: [NessaRoute]) -> Bool {
    guard old.isEmpty, new.count == 1, case .chat(_, _, inPlace: true) = new[0] else {
      return false
    }
    return true
  }

  /// The transaction a move from `old` to `new` runs in: one with animations off when the
  /// chat opens in place, so the stack doesn't slide; otherwise a plain one.
  static func transaction(from old: [NessaRoute], to new: [NessaRoute]) -> Transaction {
    var transaction = Transaction()
    transaction.disablesAnimations = opensInPlace(from: old, to: new)
    return transaction
  }
}
