import Foundation

/// What is asked of the gateway when something is followed.
struct GatewayFollowParams: Encodable, Sendable {
  var followId = ""
  var after: String?
  var sessionId: String?
  var projectId: String?
  var closedSince: UInt64?
}

/// Reads what one follow tells and passes it on to who asked.
protocol GatewayFollowReader: Sendable {
  mutating func take(_ change: Data?, starts: Bool, more: Bool) throws
  func refusal(_ code: String) -> any Error
  func finish(_ error: (any Error)?)
}

/// Everything one connection follows, owned by the socket actor. The phone names each follow
/// before it asks, so nothing told can come before its name is known.
struct GatewayFollows {
  enum Heard: Equatable {
    case other, taken
    /// The follow could not be read; the gateway still has to be told to stop it.
    case stop(followID: String)
    case again(token: String, after: Duration)
  }
  private struct Open {
    let method: String
    let slot: String?
    var params: GatewayFollowParams
    var reader: any GatewayFollowReader
    var turn = 0
    var admitted = false
    var openedAt = ContinuousClock.now
    var pause = GatewayFollows.firstPause
  }
  private static let firstPause = Duration.milliseconds(250)
  private static let longestPause = Duration.seconds(10)
  private var open: [String: Open] = [:]
  private var endedEarly: [String: any Error] = [:]
  var count: Int { open.count }

  /// Tokens of the follows a new one in `slot` replaces.
  func holding(_ slot: String) -> [String] {
    open.filter { $0.value.slot == slot }.map(\.key)
  }
  func holds(_ token: String) -> Bool { open[token] != nil }

  mutating func earlyEnd(_ token: String) -> (any Error)? {
    endedEarly.removeValue(forKey: token)
  }

  mutating func admit(_ token: String) throws {
    if let error = earlyEnd(token) { throw error }
    guard open[token] != nil else { throw CancellationError() }
    open[token]?.admitted = true
  }

  mutating func begin(
    _ token: String, method: String, params: GatewayFollowParams, slot: String?,
    reader: any GatewayFollowReader
  ) {
    open[token] = Open(method: method, slot: slot, params: params, reader: reader)
  }

  /// Names the next ask of a follow and says what to send. Nil once it was left.
  mutating func ask(_ token: String) -> (method: String, params: GatewayFollowParams)? {
    guard var follow = open[token] else { return nil }
    follow.turn += 1
    follow.params.followId = "\(token)/\(follow.turn)"
    follow.openedAt = .now
    open[token] = follow
    return (follow.method, follow.params)
  }

  /// Ends a follow here, and answers the name the gateway knows it by.
  mutating func leave(_ token: String, throwing error: (any Error)? = nil) -> String? {
    guard let follow = open.removeValue(forKey: token) else { return nil }
    follow.reader.finish(error)
    return follow.params.followId
  }

  mutating func finishAll(_ error: any Error) {
    let follows = open.values
    open.removeAll()
    endedEarly.removeAll()
    for follow in follows { follow.reader.finish(error) }
  }

  /// A name no longer followed is ignored. What cannot be read ends only its own follow.
  mutating func receive(_ name: String, payload: Data) -> Heard {
    guard name == "follows.changed" || name == "follows.ended" else { return .other }
    guard let told = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any],
      let followID = told["followId"] as? String,
      let token = followID.split(separator: "/").first.map(String.init),
      var follow = open[token], follow.params.followId == followID
    else { return .taken }
    do {
      if name == "follows.ended" {
        guard let again = told["again"] as? Bool else { throw NessaGatewayError.invalidFrame }
        if again { return .again(token: token, after: rest(token)) }
        let code = (told["refusal"] as? [String: Any])?["code"] as? String
        guard let code else { throw NessaGatewayError.invalidFrame }
        end(token, throwing: follow.reader.refusal(code))
        return .taken
      }
      let change = try told["change"].map {
        try JSONSerialization.data(withJSONObject: $0, options: .fragmentsAllowed)
      }
      try follow.reader.take(
        change, starts: told["whole"] as? Bool == true, more: told["more"] as? Bool == true)
      if let place = told["place"] as? String { follow.params.after = place }
      open[token] = follow
      return .taken
    } catch {
      end(token, throwing: error)
      return .stop(followID: followID)
    }
  }

  private mutating func end(_ token: String, throwing error: any Error) {
    if open[token]?.admitted == false { endedEarly[token] = error }
    _ = leave(token, throwing: error)
  }

  /// How long to wait before asking again. It grows while the follow keeps ending early.
  private mutating func rest(_ token: String) -> Duration {
    guard var follow = open[token] else { return Self.firstPause }
    if ContinuousClock.now - follow.openedAt > Self.longestPause {
      follow.pause = Self.firstPause
    }
    let pause = follow.pause
    follow.pause = min(pause * 2, Self.longestPause)
    open[token] = follow
    return pause
  }
}

/// One chat's view. While the gateway reads a long history in, its views are unfinished; they
/// are shown only until a whole one was, and never as a place to go on from.
struct ChatFollowReader: GatewayFollowReader {
  let conversationID: String
  let continuation: AsyncThrowingStream<ConversationUpdate, Error>.Continuation
  private var shownWhole: Bool

  init(
    conversationID: String, shown: ConversationCursor?,
    continuation: AsyncThrowingStream<ConversationUpdate, Error>.Continuation
  ) {
    self.conversationID = conversationID
    self.continuation = continuation
    shownWhole = shown.map { !$0.isUnfinished } ?? false
  }

  mutating func take(_ change: Data?, starts: Bool, more: Bool) throws {
    struct Viewed: Decodable {
      let cursor: ConversationCursor
      let view: NessaConversationView
    }
    guard let change else { return }
    let told = try JSONDecoder().decode(Viewed.self, from: change)
    guard told.view.conversationId == conversationID else { throw NessaGatewayError.invalidFrame }
    guard more else {
      shownWhole = true
      continuation.yield(.view(told.cursor, told.view))
      return
    }
    if !shownWhole { continuation.yield(.view(told.cursor.unfinished, told.view)) }
  }
  func refusal(_ code: String) -> any Error { ConversationFeedEnded(code: code) }
  func finish(_ error: (any Error)?) { continuation.finish(throwing: error) }
}

/// The list of chats: its own rows, what runs in them, and what other gateways share. A fresh
/// start is shown once it is whole.
struct ChatListFollowReader: GatewayFollowReader {
  private struct Row: Decodable {
    let sessionId: String
    let title: String?
    let preview: String?
    let updatedAtMs: Double
    let projectId: String?
    let ask: Lossy<OwnerAsk>?
    let questions: [NessaQuestionEntry]?
  }
  private struct Live: Decodable {
    let sessionId: String
    let running: Bool
  }
  private struct LivePart: Decodable, FollowPart {
    let part: Int
    let of: Int
    let sessions: [Live]
  }
  private struct SharedPart: Decodable, FollowPart {
    let part: Int
    let of: Int
    let complete: Bool
    let sessions: [NessaConversation]
  }
  private struct Change: Decodable {
    let rows: [Row]?
    let removed: String?
    let live: LivePart?
    let shared: SharedPart?
  }
  let continuation: AsyncThrowingStream<ConversationUpdate, Error>.Continuation
  private var rows: [String: Row] = [:]
  private var liveParts = HeldFollowParts<LivePart>()
  private var sharedParts = HeldFollowParts<SharedPart>()
  private var running: Set<String> = []
  private var shared: [String: NessaConversation] = [:]

  init(continuation: AsyncThrowingStream<ConversationUpdate, Error>.Continuation) {
    self.continuation = continuation
  }

  mutating func take(_ change: Data?, starts: Bool, more: Bool) throws {
    if starts {
      rows = [:]
      liveParts = .init()
      sharedParts = .init()
    }
    if let change {
      let told = try JSONDecoder().decode(Change.self, from: change)
      for row in told.rows ?? [] { rows[row.sessionId] = row }
      if let removed = told.removed { rows[removed] = nil }
      if let live = told.live, let parts = liveParts.take(live) {
        running = Set(parts.flatMap(\.sessions).filter(\.running).map(\.sessionId))
      }
      if let part = told.shared, let parts = sharedParts.take(part) {
        if parts.allSatisfy(\.complete) { shared = [:] }
        for chat in parts.flatMap(\.sessions) { shared[chat.conversationId] = chat }
      }
    }
    if !more { continuation.yield(.list(whole)) }
  }
  func refusal(_ code: String) -> any Error { ConversationFeedEnded(code: code) }
  func finish(_ error: (any Error)?) { continuation.finish(throwing: error) }

  private var whole: NessaConversationList {
    let own = rows.values.map {
      NessaConversation(
        conversationId: $0.sessionId, title: $0.title, preview: $0.preview,
        updatedAtMs: $0.updatedAtMs, running: running.contains($0.sessionId),
        channelId: $0.projectId, ask: $0.ask?.value, questions: $0.questions)
    }
    let others = shared.values.filter { rows[$0.conversationId] == nil }
    let sorted = (own + others).sorted {
      $0.updatedAtMs != $1.updatedAtMs
        ? $0.updatedAtMs > $1.updatedAtMs : $0.conversationId < $1.conversationId
    }
    return NessaConversationList(conversations: sorted, complete: true)
  }
}

private protocol FollowPart: Sendable {
  var part: Int { get }
  var of: Int { get }
}

/// Holds the parts of something told in parts until every one is there.
private struct HeldFollowParts<Part: FollowPart>: Sendable {
  private var parts: [Int: Part] = [:]
  private var of = 0
  mutating func take(_ part: Part) -> [Part]? {
    if part.of != of { parts = [:] }
    of = part.of
    parts[part.part] = part
    return parts.count == of ? Array(parts.values) : nil
  }
}

/// The tasks. A card this build cannot read is left out; the rest still counts.
struct TaskFollowReader: GatewayFollowReader {
  private struct Change: Decodable { let issue: Lossy<IssueCardDTO>? }
  let continuation: AsyncThrowingStream<NessaTaskUpdate, Error>.Continuation
  private var told: [NessaTask] = []
  private var starting = false

  init(continuation: AsyncThrowingStream<NessaTaskUpdate, Error>.Continuation) {
    self.continuation = continuation
  }

  mutating func take(_ change: Data?, starts: Bool, more: Bool) throws {
    if starts {
      told = []
      starting = true
    }
    if let change {
      let issue = try JSONDecoder().decode(Change.self, from: change).issue
      if let task = issue?.value?.task { told.append(task) }
    }
    guard !more else { return }
    if starting {
      continuation.yield(.whole(told))
    } else if !told.isEmpty {
      continuation.yield(.changed(told))
    }
    told = []
    starting = false
  }
  func refusal(_ code: String) -> any Error { NessaTaskRefusal(code: code) }
  func finish(_ error: (any Error)?) { continuation.finish(throwing: error) }
}
