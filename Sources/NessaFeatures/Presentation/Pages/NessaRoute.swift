import Foundation

/// Navigation destinations in `NessaMessagesView`'s `NavigationStack`.
///
/// Every destination that names a conversation, channel, project, decision, or task carries
/// a gateway-qualified identifier so it always resolves to its owning per-gateway store.
enum NessaRoute: Hashable {
  case chat(id: GatewayItemID, focusComposer: Bool)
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
  /// Tasks: every project's (nil), or one project's on its owning gateway.
  case tasks(project: GatewayItemID?)
  case task(GatewayItemID)
  /// The person's settings, and the pages under them.
  case settings
  case account
  case organization
  case devices
  case macDetail(UUID)
  case about
  /// The chats archived from Agents.
  case archived
  /// The chats an approved Mac shares, and one of them, read-only.
  case linkedChats(UUID)
  case linkedChat(UUID, String)

  var conversationID: GatewayItemID? {
    if case .chat(let id, _) = self { return id }
    return nil
  }

  /// The gateway this route belongs to, or `nil` for cross-Mac or app-level screens.
  var gatewayID: GatewayID? {
    switch self {
    case .chat(let id, _):
      return id.gateway
    case .channel(let item), .projectThreads(let item):
      return item.gateway
    case .decision(let id, _):
      return id.gateway
    case .tasks(let project):
      return project?.gateway
    case .task(let id):
      return id.gateway
    case .decisions, .agents, .settings, .account, .organization, .devices,
      .macDetail, .about, .archived, .linkedChats, .linkedChat:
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
}
