import Foundation

/// Something that happened in a chat while nobody was looking at it.
public struct WorkAlert: Identifiable, Equatable, Sendable {
  public enum Kind: String, CaseIterable, Sendable { case needsYou, finished, failed, handoff }
  /// An answer the alert itself can carry back.
  public struct Answer: Identifiable, Hashable, Sendable {
    /// The review's own option.
    public let id: String
    public let label: String
    public let allows: Bool
    public init(id: String, label: String, allows: Bool) {
      self.id = id
      self.label = label
      self.allows = allows
    }
  }
  /// One for one thing: the same thing told again takes the earlier one's place.
  public let id: String
  public let kind: Kind
  public let gateway: GatewayID
  /// The chat it is about; nil for a handoff not taken yet.
  public let chat: String?
  /// The waiting review's key, to answer it.
  public let review: String?
  /// The invitation of an offered handoff, to open it.
  public let handoff: String?
  public let title: String
  public let detail: String
  public let body: String
  public let answers: [Answer]
  public init(
    id: String, kind: Kind, gateway: GatewayID, chat: String?, review: String? = nil,
    handoff: String? = nil, title: String, detail: String = "", body: String = "", answers: [Answer] = []
  ) {
    self.id = id
    self.kind = kind
    self.gateway = gateway
    self.chat = chat
    self.review = review
    self.handoff = handoff
    self.title = title
    self.detail = detail
    self.body = body
    self.answers = answers
  }

  static func review(
    _ review: WaitingReviews.Review, asks permission: NessaPermission?, in chat: String?,
    at gateway: GatewayID
  ) -> WorkAlert {
    let decision = permission.map { NessaDecision.from(permission: $0, fallbackBackground: nil) }
    return WorkAlert(
      id: reviewID(review, at: gateway), kind: .needsYou, gateway: gateway,
      chat: review.conversationId, review: permission?.review,
      title: decision?.question ?? "Your answer is needed", detail: chat ?? "",
      body: permission.flatMap(asked) ?? review.tool,
      // What an agent would get is read before it is given.
      answers: (decision?.grants.isEmpty == false ? [] : decision?.choices ?? []).map {
        Answer(id: $0.id, label: $0.label, allows: $0.option.effect == "allow")
      })
  }
  static func reviewID(_ review: WaitingReviews.Review, at gateway: GatewayID) -> String {
    reviewPrefix(at: gateway)
      + [review.conversationId, review.executionId, review.permissionId].joined(separator: "/")
  }
  static func reviewPrefix(at gateway: GatewayID) -> String { "review/\(gateway.rawValue)/" }

  static func ended(_ chat: NessaConversation, failed words: String?, at gateway: GatewayID)
    -> WorkAlert
  {
    WorkAlert(
      id: endedID(chat.id, at: gateway), kind: words == nil ? .finished : .failed,
      gateway: gateway, chat: chat.id, title: chat.title ?? "Your chat",
      detail: words == nil ? "Finished" : "Didn’t finish",
      body: words ?? chat.preview ?? "")
  }
  static func endedID(_ chat: String, at gateway: GatewayID) -> String {
    "ended/\(gateway.rawValue)/\(chat)"
  }

  static func handoff(_ handoff: Handoff, at gateway: GatewayID) -> WorkAlert {
    WorkAlert(
      id: handoffID(handoff.id, at: gateway), kind: .handoff, gateway: gateway,
      chat: handoff.chat, handoff: handoff.id,
      title: "\(handoff.person) hands you a chat", body: handoff.title ?? "")
  }

  static func handoffID(_ handoff: String, at gateway: GatewayID) -> String {
    "handoff/\(gateway.rawValue)/\(handoff)"
  }

  /// The one line that says what is asked for: the command, or the file it is about.
  private static func asked(_ permission: NessaPermission) -> String? {
    let raw = permission.argumentsJson.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let json = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) else {
      return raw.isEmpty ? nil : raw
    }
    guard let words = json as? [String: Any] else { return nil }
    return ["command", "file_path", "path", "url", "summary"].lazy
      .compactMap { words[$0] as? String }.first { !$0.isEmpty }
  }
}

/// What the person did with an alert: opened it, or gave one of its answers.
public struct AlertTap: Equatable, Sendable {
  /// The computer's id as the alert carried it.
  public let gateway: String
  public let chat: String?
  public let review: String?
  /// The invitation of an offered handoff.
  public let handoff: String?
  /// The chosen answer's id; nil for a plain tap.
  public let answer: String?
  public init(
    gateway: String, chat: String?, review: String? = nil, handoff: String? = nil,
    answer: String? = nil
  ) {
    self.gateway = gateway
    self.chat = chat
    self.review = review
    self.handoff = handoff
    self.answer = answer
  }
}

/// What one computer's chats are doing, as far as an alert can come of it.
public struct WorkMoment: Equatable, Sendable {
  /// Nil until this connection announced them, as are the handoffs until they are read.
  public var reviews: [WaitingReviews.Review]?
  public var running: Set<String>
  public var handoffs: [Handoff]?
  public init(
    reviews: [WaitingReviews.Review]? = nil, running: Set<String> = [], handoffs: [Handoff]? = nil
  ) {
    self.reviews = reviews
    self.running = running
    self.handoffs = handoffs
  }
}

/// What changed from one moment to the next. What a connection starts with is no news: it is on
/// the phone's screens already, and an alert about it would come late.
public struct WorkNews: Equatable, Sendable {
  public var asked: [WaitingReviews.Review] = []
  /// Answered or no longer waiting, so an alert about it says something untrue.
  public var settled: [WaitingReviews.Review] = []
  public var ended: Set<String> = []
  public var begun: Set<String> = []
  public var offered: [Handoff] = []

  public init(from old: WorkMoment, to new: WorkMoment) {
    if let before = old.reviews, let now = new.reviews {
      asked = now.filter { !before.contains($0) }
      settled = before.filter { !now.contains($0) }
    }
    ended = old.running.subtracting(new.running)
      .subtracting((new.reviews ?? []).map(\.conversationId))
    begun = new.running.subtracting(old.running)
    if let before = old.handoffs, let now = new.handoffs {
      let known = Set(before.filter(\.offered).map(\.id))
      offered = now.filter { $0.offered && !known.contains($0.id) }
    }
  }
}
