import Foundation

/// A chat one person hands to another, whole: offered to this person, or given or received by them.
public struct Handoff: Identifiable, Hashable, Sendable {
  public enum Side: String, Sendable { case given, received }
  public enum Stage: String, Sendable { case asked, theirs, returning, arriving, here, over }
  public let id: String
  /// Waiting for this person's answer.
  public let offered: Bool
  public let side: Side
  public let stage: Stage
  public let person: String
  public let title: String
  /// The chat, once it is on this computer.
  public let chat: String?
  public let bytes: Int?
  public let atMs: Double?
  /// What is in the way, in the computer's code.
  public let trouble: String?
  public init(
    id: String, offered: Bool = false, side: Side, stage: Stage, person: String, title: String,
    chat: String? = nil, bytes: Int? = nil, atMs: Double? = nil, trouble: String? = nil
  ) {
    self.id = id
    self.offered = offered
    self.side = side
    self.stage = stage
    self.person = person
    self.title = title
    self.chat = chat
    self.bytes = bytes
    self.atMs = atMs
    self.trouble = trouble
  }
}

public enum HandoffWish: String, Sendable {
  case cancel
  case takeBack = "take_back"
  case handBack = "hand_back"
}

/// `handovers.*`.
public protocol HandoffsGateway: Sendable {
  func handoffs() async throws -> [Handoff]
  func changes() async -> AsyncStream<Void>
  func accept(_ id: String, into project: String?) async throws
  func decline(_ id: String) async throws
  func start(chat: String, to person: String) async throws
  func end(chat: String, by wish: HandoffWish) async throws
}
