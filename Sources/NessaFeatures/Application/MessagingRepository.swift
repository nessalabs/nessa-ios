import Foundation

/// Application port implemented by the product WebSocket adapter.
public protocol MessagingRepository: Sendable {
  var attachmentPolicy: AttachmentPolicy { get }
  func connect(address: String, credential: String, instance: String) async throws
  func list() async throws -> NessaConversationList
  /// The archived chats, which `list` leaves out; the gateway owns which they are.
  func listArchived() async throws -> NessaConversationList
  /// Archive or unarchive one chat on the gateway.
  func setArchived(_ archived: Bool, conversationID: String) async throws
  func read(_ id: String) async throws -> NessaConversationView
  func create(agent: String?, model: String?) async throws -> String
  /// A chat in `channel`; nil is the default channel.
  func create(agent: String?, model: String?, channel: String?) async throws -> String
  /// A chat under the id the phone chose, so it can be shown before it is made. Returns the id
  /// the chat was made under, which a repository that picks its own ids may not honour.
  func create(conversationID: String, agent: String?, model: String?, channel: String?)
    async throws -> String
  @discardableResult
  func send(_ text: String, attachments: [DraftAttachment], conversationID: String) async throws
    -> String
  /// A message sent as the turn the phone already shows it under, so the turn it becomes
  /// keeps that identity. Returns the turn's id, which a repository that picks its own ids may
  /// not honour.
  @discardableResult
  func send(
    _ text: String, attachments: [DraftAttachment], conversationID: String, executionID: String
  ) async throws -> String
  func answer(_ permission: NessaPermission, option: NessaPermission.Option, conversationID: String)
    async throws
  func delete(_ conversationID: String) async throws
  func imageData(for attachment: NessaStoredAttachment) async throws -> Data?
  func disconnect() async
}

public protocol NessaCredentialStoring: Sendable {
  func load() -> String?
  func save(_ credential: String) throws
}

extension MessagingRepository {
  public var attachmentPolicy: AttachmentPolicy { .development }
  /// A repository that knows no channels makes every chat in the default one.
  public func create(agent: String?, model: String?, channel: String?) async throws -> String {
    try await create(agent: agent, model: model)
  }
  public func create(conversationID: String, agent: String?, model: String?, channel: String?)
    async throws -> String
  {
    try await create(agent: agent, model: model, channel: channel)
  }
  public func imageData(for attachment: NessaStoredAttachment) async throws -> Data? { nil }
  /// A repository that picks its own turn ids sends as it always does.
  @discardableResult
  public func send(
    _ text: String, attachments: [DraftAttachment], conversationID: String, executionID: String
  ) async throws -> String {
    try await send(text, attachments: attachments, conversationID: conversationID)
  }
  @discardableResult
  public func send(_ text: String, conversationID: String) async throws -> String {
    try await send(text, attachments: [], conversationID: conversationID)
  }
}
