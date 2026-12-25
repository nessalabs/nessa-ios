import Foundation

/// Replacement publications for the live UI. Retained physical replication is a separate port.
/// `after` is the place of the last whole view shown: only whole views come after it.
public protocol ConversationFollowing: Sendable {
  func follow(_ conversationID: String?, after: ConversationCursor?) async throws
    -> AsyncThrowingStream<ConversationUpdate, Error>
}

public enum ConversationUpdate: Sendable {
  case list(NessaConversationList)
  case view(ConversationCursor, NessaConversationView)
}

public struct ConversationCursor: Codable, Equatable, Sendable {
  public let incarnation: String
  public let position: String
  private(set) var isUnfinished = false
  public var offset: UInt64 { UInt64(position)! }
  public init(incarnation: String, position: String) throws {
    guard !incarnation.isEmpty, incarnation.unicodeScalars.count <= 128,
      !position.isEmpty, position.utf8.allSatisfy({ (48...57).contains($0) }),
      position == "0" || position.first != "0", UInt64(position) != nil
    else { throw NessaGatewayError.invalidFrame }
    self.incarnation = incarnation
    self.position = position
  }
  private init(_ incarnation: String, at position: String, isUnfinished: Bool = false) {
    self.incarnation = incarnation
    self.position = position
    self.isUnfinished = isUnfinished
  }
  static let restored = ConversationCursor("restored", at: "1")
  /// The place of a view the gateway has not finished reading: every whole view is ahead of it.
  var unfinished: ConversationCursor {
    .init(incarnation, at: "0", isUnfinished: true)
  }
  private enum CodingKeys: String, CodingKey { case incarnation, position }
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    try self.init(
      incarnation: values.decode(String.self, forKey: .incarnation),
      position: values.decode(String.self, forKey: .position))
  }
}

/// The gateway refused to go on telling. What ends for a while is followed again below this.
public struct ConversationFeedEnded: Error, LocalizedError, Sendable {
  public let code: String
  public init(code: String) { self.code = code }
  public var errorDescription: String? {
    code == "response_too_large"
      ? "This chat is too large for a live update."
      : "The gateway refused live updates for this chat."
  }
}
