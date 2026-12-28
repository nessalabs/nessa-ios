import Foundation

/// A chat one person hands to another, whole. It has one owner at a time.
public struct Handoff: Identifiable, Hashable, Sendable {
  public enum Side: String, Sendable { case given, received }
  public enum Stage: String, Sendable {
    /// Waits for the other person's answer; for an offer, for this person's.
    case asked
    /// The other person has the chat.
    case theirs
    /// On its way back to who handed it off.
    case returning
    /// Accepted here, still coming in.
    case arriving
    /// A received chat, open here: an ordinary chat now.
    case here
    /// A received chat that went back.
    case over
  }
  /// An offer's invitation, or the chat of one that was answered.
  public let id: String
  /// Waiting for this person's answer.
  public let offered: Bool
  public let side: Side
  public let stage: Stage
  /// The other person's username.
  public let person: String
  /// `nil` when only the chat itself knows its title.
  public let title: String?
  /// The chat on this computer, once there is one.
  public let chat: String?
  public let bytes: Int?
  public let atMs: Double?
  /// What is in the way or worth knowing, in the computer's words.
  public let note: String?
  /// It went wrong on its way back, so its owner can still take it back.
  public let stuck: Bool
  public init(
    id: String, offered: Bool = false, side: Side, stage: Stage, person: String,
    title: String? = nil, chat: String? = nil, bytes: Int? = nil, atMs: Double? = nil,
    note: String? = nil, stuck: Bool = false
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
    self.note = note
    self.stuck = stuck
  }

  /// The one way its person can end it now.
  public var wish: HandoffWish? {
    if offered { return nil }
    switch stage {
    case .asked: return .cancel
    case .theirs: return .takeBack
    case .here: return .handBack
    case .returning: return side == .given && stuck ? .takeBack : nil
    case .arriving, .over: return nil
    }
  }
}

public enum HandoffWish: String, Sendable {
  case cancel
  case takeBack = "take_back"
  case handBack = "hand_back"
}

/// The handoffs a computer told, offers first.
public struct HandoffList: Equatable, Sendable {
  public var items: [Handoff]
  /// Why the offers can't be read now, in the computer's words.
  public var trouble: String?
  public init(items: [Handoff], trouble: String? = nil) {
    self.items = items
    self.trouble = trouble
  }

  /// What a project's page lists. An offer or a chat still arriving is in no project yet, so
  /// every project lists it; a sent chat is listed where it lives. A received chat that is open
  /// is an ordinary chat and one that went back is done, so neither is listed.
  public func shown(where isInProject: (String) -> Bool) -> (received: [Handoff], sent: [Handoff]) {
    (
      items.filter { $0.offered || $0.stage == .arriving },
      items.filter { item in
        item.side == .given && (item.chat.map(isInProject) ?? false)
      }
    )
  }
}

/// What came of an answer or a wish. `stays` says why nothing changed, in the computer's words.
public struct HandoffOutcome: Equatable, Sendable {
  public var chat: String?
  public var stays: String?
  public init(chat: String? = nil, stays: String? = nil) {
    self.chat = chat
    self.stays = stays
  }
}

/// `handovers.*`.
public protocol HandoffsGateway: Sendable {
  func handoffs() async throws -> HandoffList
  /// Says only to read the list again.
  func changes() async -> AsyncStream<Void>
  /// Answers once the chat is open here, or with why it isn't yet.
  func accept(_ id: String, into project: String?) async throws -> HandoffOutcome
  func decline(_ id: String) async throws -> HandoffOutcome
  func start(chat: String, to person: String) async throws -> HandoffOutcome
  func end(chat: String, by wish: HandoffWish) async throws -> HandoffOutcome
}
