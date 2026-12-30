import SwiftUI

/// Navigation destinations in `NessaMessagesView`'s `NavigationStack`.
///
/// Every destination that reads one gateway's store (a conversation, channel, project,
/// decision, task, a Mac's task list, or its archived chats) carries that gateway, so it always
/// resolves to its owning per-gateway store and never shows another Mac's content when the
/// current Mac changes underneath it.
enum NessaRoute: Hashable {
  /// `inPlace`: a chat just started from Home, which takes Home's place
  /// where it stands instead of sliding in over it (see `opensInPlace`).
  case chat(id: GatewayItemID, focusComposer: Bool, inPlace: Bool = false)
  /// One project: its coordinator chat.
  case channel(GatewayItem<NessaChannel>)
  /// Every thread in one project.
  case projectThreads(GatewayItem<NessaChannel>)
  /// The decision pager opened on one decision.
  case decision(id: GatewayItemID)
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
  case appearance
  case about
  /// One gateway's archived chats.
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

  /// `path` with the chat `id` a link leads to on top, over what the link stands in, so Back
  /// returns there even where the chat is open further down. A chat linking to itself stays.
  static func following(chat id: GatewayItemID, in path: [NessaRoute]) -> [NessaRoute] {
    if path.last?.conversationID == id { return path }
    return path + [.chat(id: id, focusComposer: false)]
  }

  var conversationID: GatewayItemID? {
    if case .chat(let id, _, _) = self { return id }
    return nil
  }

  /// Shows the chat `id`, a question in it or its changes: nothing once the chat is gone.
  func isAbout(chat id: GatewayItemID) -> Bool {
    switch self {
    case .chat(let own, _, _), .decision(let own): own == id
    case .place(let place, let gateway):
      switch place {
      case .changes(let chat), .changeGuide(let chat), .changedFile(let chat, _),
        .changeNotes(let chat), .question(let chat, _):
        GatewayItemID(gateway: gateway, raw: chat) == id
      default: false
      }
    default: false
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

  /// The gateway this route belongs to, or `nil` for cross-Mac or app-level screens.
  var gatewayID: GatewayID? {
    switch self {
    case .chat(let id, _, _):
      return id.gateway
    case .channel(let item), .projectThreads(let item):
      return item.gateway
    case .decision(let id):
      return id.gateway
    case .archived(let gateway):
      return gateway
    case .task(let id):
      return id.gateway
    case .place(_, let gateway):
      return gateway
    case .settings, .account, .organization, .devices,
      .macDetail, .alerts, .appearance, .about, .linkedChats, .linkedChat:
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
