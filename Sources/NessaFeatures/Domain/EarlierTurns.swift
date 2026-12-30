import Foundation

/// A place in a turn: the part, counted from the turn's first, and the UTF-8 byte within it.
public struct NessaPartPosition: Codable, Sendable, Equatable, Hashable {
  public let part: Int
  public let byte: Int
  public init(part: Int, byte: Int) {
    self.part = part
    self.byte = byte
  }
}

/// A place in a chat's history: a turn's start (before the person's message) when `at` is
/// absent, otherwise a place among the turn's parts.
public struct NessaConversationPoint: Codable, Sendable, Equatable, Hashable {
  public let executionId: String
  public let at: NessaPartPosition?
  private enum CodingKeys: String, CodingKey { case executionId = "turnId", at }
  public init(executionId: String, at: NessaPartPosition? = nil) {
    self.executionId = executionId
    self.at = at
  }
  /// Where `turn` starts: inside it when the view begins partway through it.
  public init(startOf turn: NessaTurn) {
    self.init(executionId: turn.executionId, at: turn.startsAt)
  }
  /// Comparable only within one turn.
  fileprivate var place: Int { at.map { $0.part << 32 | $0.byte } ?? -1 }
}

/// One page of `sessions.getEarlier`: what came before a point, oldest first.
public struct NessaEarlierPage: Codable, Sendable, Equatable {
  public let conversationId: String
  public let messages: [NessaTurn]
  public let more: Bool
  public let truncated: Bool
  private enum CodingKeys: String, CodingKey {
    case conversationId = "sessionId", messages, more, truncated, tools
  }
  public init(conversationId: String, messages: [NessaTurn], more: Bool, truncated: Bool) {
    self.conversationId = conversationId
    self.messages = messages
    self.more = more
    self.truncated = truncated
  }
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    conversationId = try container.decode(String.self, forKey: .conversationId)
    more = try container.decode(Bool.self, forKey: .more)
    truncated = try container.decode(Bool.self, forKey: .truncated)
    messages = NessaTurn.giving(
      try container.decodeIfPresent([NessaTool].self, forKey: .tools) ?? [],
      to: try container.decode([NessaTurn].self, forKey: .messages))
  }
  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(conversationId, forKey: .conversationId)
    try container.encode(messages, forKey: .messages)
    try container.encode(more, forKey: .more)
    try container.encode(truncated, forKey: .truncated)
    try container.encode(messages.flatMap { $0.tools ?? [] }, forKey: .tools)
  }
}

/// The turns read before a chat's view, oldest first, as the reader scrolled back. The view
/// lists the newest turns and says `earlier` when more came before; each page ends exactly
/// where the one after it starts, so a turn split between two pages is one turn again.
public struct EarlierTurns: Sendable, Equatable {
  public var messages: [NessaTurn]
  /// Something comes before the first message.
  public var more: Bool
  /// A page left out something no read gives back.
  public var truncated: Bool
  /// The stretch between these and the view could not be read, yet.
  public var lost: Bool
  /// Where these end: the view's first point they were read before.
  public var end: NessaConversationPoint
  public init(
    messages: [NessaTurn], more: Bool, truncated: Bool, lost: Bool = false,
    end: NessaConversationPoint
  ) {
    self.messages = messages
    self.more = more
    self.truncated = truncated
    self.lost = lost
    self.end = end
  }

  /// Pieces of turns, oldest first: `newer` after `older`, a turn split between them one turn
  /// again. The newer piece starts where the older ends, so a part it cut partway continues the
  /// older piece's last part. The joined turn says what the newer piece says of it now (its
  /// status, its error) and keeps the person's message and start from the older.
  public static func joined(_ older: [NessaTurn], _ newer: [NessaTurn]) -> [NessaTurn] {
    guard let last = older.last, let first = newer.first, last.executionId == first.executionId
    else { return older + newer }
    // Not a piece of it: the same turn whole again, which says it all.
    guard let startsAt = first.startsAt else { return older.dropLast() + newer }
    var parts = last.parts
    var rest = first.parts[...]
    if startsAt.byte > 0, let split = parts.last, let continued = rest.first {
      parts[parts.count - 1] = NessaPart(
        offset: split.offset, kind: split.kind, text: split.text + continued.text,
        messageId: split.messageId)
      rest = rest.dropFirst()
    }
    var whole = first
    whole.parts = parts + rest
    let calls = (last.tools ?? []) + (first.tools ?? [])
    whole.tools = calls.isEmpty ? nil : calls
    whole.userText = last.userText
    whole.attachments = last.attachments
    whole.files = last.files
    whole.uploads = last.uploads
    whole.agent = last.agent
    whole.startsAt = last.startsAt
    return older.dropLast() + [whole] + newer.dropFirst()
  }

  /// `page`, read before what `held` holds (or before `end`), put in front of it.
  public static func withPage(
    _ held: EarlierTurns?, _ page: NessaEarlierPage, end: NessaConversationPoint
  ) -> EarlierTurns {
    EarlierTurns(
      messages: joined(page.messages, held?.messages ?? []), more: page.more,
      truncated: page.truncated || held?.truncated == true, lost: held?.lost ?? false,
      end: held?.end ?? end)
  }

  /// `pages`, read oldest first between `held`'s end and `end`, put after it.
  public static func withGap(
    _ held: EarlierTurns, pages: [(messages: [NessaTurn], truncated: Bool)],
    end: NessaConversationPoint
  ) -> EarlierTurns {
    var result = held
    for page in pages { result.messages = joined(result.messages, page.messages) }
    result.truncated = held.truncated || pages.contains { $0.truncated }
    result.lost = false
    result.end = end
    return result
  }

  public struct Gap: Sendable, Equatable {
    /// What was read, cut back to the view's first turn when the view now starts inside it.
    public let held: EarlierTurns
    public let after: NessaConversationPoint
    public let before: NessaConversationPoint
  }

  /// Where `held` and `view` no longer meet, and what to read to join them: what lies after
  /// `after` and before `before`. Nothing when they meet, or the view lists no turn to meet.
  public static func gap(_ view: NessaConversationView, _ held: EarlierTurns) -> Gap? {
    guard let first = view.messages.first else { return nil }
    let before = NessaConversationPoint(startOf: first)
    if held.end == before { return nil }
    // Still inside the turn what was read ends in, further on: only the stretch between.
    if held.end.executionId == before.executionId, held.end.place < before.place {
      return Gap(held: held, after: held.end, before: before)
    }
    guard let inside = held.messages.firstIndex(where: { $0.executionId == before.executionId })
    else { return Gap(held: held, after: held.end, before: before) }
    var cut = held
    cut.messages = Array(held.messages[..<inside])
    cut.end = NessaConversationPoint(executionId: before.executionId)
    return Gap(held: cut, after: cut.end, before: before)
  }

  /// What `view` drew before `before`, a point in it: the turns before that turn whole, and
  /// that turn up to the point. Nil when `before` is not a place `view` drew, or `view` left
  /// something out on the way to it.
  public static func leading(_ view: NessaConversationView, before: NessaConversationPoint)
    -> [NessaTurn]?
  {
    if view.truncated { return nil }
    guard let at = view.messages.firstIndex(where: { $0.executionId == before.executionId })
    else { return nil }
    let turn = view.messages[at]
    let whole = Array(view.messages[..<at])
    guard let position = before.at else { return whole }
    // Parts and bytes count from the turn's start; this piece starts at its own.
    let from = turn.startsAt ?? NessaPartPosition(part: 0, byte: 0)
    let part = position.part - from.part
    let byte = position.byte - (part == 0 ? from.byte : 0)
    guard part >= 0, byte >= 0, part <= turn.parts.count else { return nil }
    var parts = Array(turn.parts[..<part])
    if byte > 0 {
      guard part < turn.parts.count else { return nil }
      let split = turn.parts[part]
      let bytes = Array(split.text.utf8)
      guard byte <= bytes.count, let text = String(bytes: bytes[..<byte], encoding: .utf8)
      else { return nil }
      parts.append(
        NessaPart(offset: split.offset, kind: split.kind, text: text, messageId: split.messageId))
    }
    var cut = turn
    cut.parts = parts
    return whole + [cut]
  }

  /// `view` with what was read before it in front, and `earlier` while more comes before. A
  /// view that lists everything is itself.
  public static func shown(_ view: NessaConversationView, _ held: EarlierTurns?)
    -> NessaConversationView
  {
    guard view.earlier, let held else { return view }
    var result = view
    result.messages = joined(held.messages, view.messages)
    result.earlier = held.more
    result.truncated = view.truncated || held.truncated || held.lost
    return result
  }
}

/// Whether what is shown now starts before where it started: a page was put above. Either the
/// old first turn is still there further down, or the same turn now starts earlier in itself.
/// A view that moved on drops its first turn instead.
public enum ThreadStart {
  public static func prepended(
    old: NessaConversationPoint, new: NessaConversationPoint, in turns: [NessaTurn]
  ) -> Bool {
    guard old != new else { return false }
    if old.executionId == new.executionId {
      guard let was = old.at else { return false }
      guard let now = new.at else { return true }
      return (now.part, now.byte) < (was.part, was.byte)
    }
    return turns.dropFirst().contains { $0.executionId == old.executionId }
      // The first was a message that joined a turn only now listed, which holds it.
      || turns.contains { $0.joined.contains { $0.executionId == old.executionId } }
  }
  /// Whether anything read before `old` is drawn. A page of turns with nothing to show adds no
  /// height, so no scroll follows from it.
  public static func drewBefore(
    _ old: NessaConversationPoint, in turns: [NessaTurn], shows: (NessaTurn) -> Bool
  ) -> Bool {
    if let at = old.at, let turn = turns.first(where: { $0.executionId == old.executionId }),
      drewStart(of: turn, before: at)
    {
      return true
    }
    return turns.prefix { $0.executionId != old.executionId }.contains(where: shows)
  }
  private static func drewStart(of turn: NessaTurn, before at: NessaPartPosition) -> Bool {
    // Its first part grew, and only text is cut inside a part.
    if at.byte > 0 { return true }
    if turn.startsAt == nil && turn.hasPersonContent { return true }
    let added = max(0, at.part - (turn.startsAt?.part ?? 0))
    var start = turn
    start.parts = Array(turn.parts.prefix(added))
    start.joined = []
    return !start.entries.isEmpty
  }
}
