import Foundation

/// What a decision screen shows about the chat a decision came from.
public struct DecisionSource: Equatable, Sendable {
  public let chatName: String
  public let agentName: String
  /// The project the chat belongs to; "No project" when it is in none.
  public let projectName: String
  /// The project itself, since two can share a name; empty when it is in none.
  public let projectID: String
  public let updatedAtMs: Double?
  public let preview: String?

  public init(
    chatName: String,
    agentName: String,
    projectName: String,
    projectID: String = "",
    updatedAtMs: Double?,
    preview: String?
  ) {
    self.chatName = chatName
    self.agentName = agentName
    self.projectName = projectName
    self.projectID = projectID
    self.updatedAtMs = updatedAtMs
    self.preview = preview
  }
}

extension MessagesViewModel {
  /// The project a chat belongs to, or nil when it is in none.
  func projectName(of id: String) -> String? {
    guard let channel = conversation(withID: id)?.channelId else { return nil }
    return channels.first { $0.id == channel }?.name
  }

  /// Whether a chat is its project's own, which the project opens at.
  func isCoordinator(_ id: String) -> Bool { channels.contains { $0.coordinator == id } }

  /// The id of the project a chat belongs to; empty when it is in none.
  func projectID(of id: String) -> String {
    guard let channel = conversation(withID: id)?.channelId,
      channels.contains(where: { $0.id == channel })
    else { return "" }
    return channel
  }

  /// What waits in a chat for leave or a decision: its agent's requests, then the agent's own ask.
  func reviews(in id: String) -> [NessaPermission] {
    (shownView(id)?.permissions ?? []) + [ask(in: id)].compactMap(\.self)
  }

  func decisionSource(for id: String) -> DecisionSource {
    let conversation = conversation(withID: id)
    let preview = conversation?.preview?.trimmingCharacters(in: .whitespacesAndNewlines)
    return DecisionSource(
      chatName: chatName(id), agentName: agentName(for: id),
      projectName: projectName(of: id) ?? NessaChannel.noProject.name,
      projectID: projectID(of: id),
      updatedAtMs: conversation?.updatedAtMs,
      preview: preview?.isEmpty == false ? preview : nil)
  }

  /// The latest thing said in the chat, which reads as the decision's background:
  /// the agent's last reply, else the person's last prompt, else the list preview.
  func decisionBackground(for id: String) -> String? {
    if let turn = shownView(id)?.messages.last {
      let reply = turn.displayBubbles.map(\.text).joined(separator: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
      if !reply.isEmpty { return reply }
      let prompt = turn.userText.trimmingCharacters(in: .whitespacesAndNewlines)
      if !prompt.isEmpty { return prompt }
    }
    return decisionSource(for: id).preview
  }

  private func conversation(withID id: String) -> NessaConversation? {
    conversations.first { $0.id == id }
  }
}
