import Foundation

/// A channel as the gateway lists it: a named place a conversation belongs to, whose agents
/// work in its folder.
public struct NessaChannel: Codable, Identifiable, Sendable, Equatable, Hashable {
  public var id: String { channelId }
  public let channelId: String
  public let name: String
  public let folder: String
  /// The agent the channel's chats run on; nil takes the gateway's default.
  public let agent: String?
  /// The channel's one coordinator chat, the same id on every device; the project opens at it
  /// while `coordinatorOn`. It may not exist yet: the first message makes it.
  public let coordinatorConversationId: String?
  public let coordinatorOn: Bool
  public init(
    channelId: String, name: String, folder: String, agent: String? = nil,
    coordinatorConversationId: String? = nil, coordinatorOn: Bool = false
  ) {
    self.channelId = channelId
    self.name = name
    self.folder = folder
    self.agent = agent
    self.coordinatorConversationId = coordinatorConversationId
    self.coordinatorOn = coordinatorOn
  }
  private enum CodingKeys: String, CodingKey {
    case channelId = "projectId", name, folder, agent
    case coordinatorConversationId = "coordinatorSessionId", coordinatorOn
  }
  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      channelId: try c.decode(String.self, forKey: .channelId),
      name: try c.decode(String.self, forKey: .name),
      folder: try c.decode(String.self, forKey: .folder),
      agent: try c.decodeIfPresent(String.self, forKey: .agent),
      coordinatorConversationId: try c.decodeIfPresent(String.self, forKey: .coordinatorConversationId),
      coordinatorOn: try c.decodeIfPresent(Bool.self, forKey: .coordinatorOn) ?? false)
  }
  /// The coordinator chat the project opens at, or nil when its coordinator is off.
  public var coordinator: String? { coordinatorOn ? coordinatorConversationId : nil }
  /// What a task in no project keeps as its project. The gateway lists no such channel.
  public static let defaultID = "default"
  /// The choice "no project", offered where a task's project is picked.
  static let noProject = NessaChannel(channelId: defaultID, name: "No project", folder: "")
}

/// One page of `projects.list`.
public struct NessaChannelPage: Codable, Sendable, Equatable {
  public let channels: [NessaChannel]
  public let complete: Bool
  public let cursor: String?
  private enum CodingKeys: String, CodingKey { case channels = "items", complete, cursor = "next" }
}
