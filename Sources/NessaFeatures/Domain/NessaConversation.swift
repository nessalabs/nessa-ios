import Foundation

public struct NessaConversation: Codable, Identifiable, Sendable, Equatable {
  public var id: String { conversationId }
  public let conversationId: String
  public let title: String?
  public let preview: String?
  public let updatedAtMs: Double
  public let running: Bool
  /// The channel the conversation belongs to; none for one in no channel or from a
  /// gateway that lists no channels.
  public var channelId: String? = nil
  /// What the agent put to the person and still waits for.
  public var ask: OwnerAsk? = nil
  /// The questions that hold up its turn, by key alone.
  public var questions: [NessaQuestionEntry]? = nil
  private enum CodingKeys: String, CodingKey {
    case conversationId = "sessionId", title, preview, updatedAtMs, running, ask, questions
    case channelId = "projectId"
  }
}

extension NessaConversation {
  /// An ask this build can't read leaves the chat listed without it.
  public init(from decoder: any Decoder) throws {
    let row = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      conversationId: try row.decode(String.self, forKey: .conversationId),
      title: try row.decodeIfPresent(String.self, forKey: .title),
      preview: try row.decodeIfPresent(String.self, forKey: .preview),
      updatedAtMs: try row.decode(Double.self, forKey: .updatedAtMs),
      running: try row.decode(Bool.self, forKey: .running),
      channelId: try row.decodeIfPresent(String.self, forKey: .channelId),
      ask: try? row.decodeIfPresent(OwnerAsk.self, forKey: .ask),
      questions: try? row.decodeIfPresent([NessaQuestionEntry].self, forKey: .questions))
  }
  /// Saved without what waits: it may be answered by the time the list is read again.
  public func encode(to encoder: any Encoder) throws {
    var row = encoder.container(keyedBy: CodingKeys.self)
    try row.encode(conversationId, forKey: .conversationId)
    try row.encodeIfPresent(title, forKey: .title)
    try row.encodeIfPresent(preview, forKey: .preview)
    try row.encode(updatedAtMs, forKey: .updatedAtMs)
    try row.encode(running, forKey: .running)
    try row.encodeIfPresent(channelId, forKey: .channelId)
  }
}

public struct NessaConversationList: Codable, Sendable, Equatable {
  public let conversations: [NessaConversation]
  public let complete: Bool
  private enum CodingKeys: String, CodingKey { case conversations = "items", complete }
}

public struct NessaConversationView: Codable, Sendable, Equatable {
  public let conversationId: String
  public var messages: [NessaTurn]
  /// Every review waiting in the chat, oldest first, as the gateway's view lists it: by key
  /// alone. What one asks is read on its own (`reviews.read`).
  public var reviews: [NessaReviewEntry]
  /// The listed reviews this phone has read in full, in the order `reviews` lists them. A
  /// review not read yet, or answered between the two reads, is not here.
  public var permissions: [NessaPermission]
  public var truncated: Bool
  /// Older turns, or the start of the first turn listed, came before this view. They are read
  /// a page at a time with `sessions.getEarlier` as the reader scrolls back.
  public var earlier: Bool
  /// The plan the person is following now.
  public var plan: NessaPlan? = nil
  /// Every question waiting in the chat, oldest first, by key alone, as reviews are.
  public var questions: [NessaQuestionEntry] = []
  /// The listed questions this phone has read in full, in the order `questions` lists them.
  public var asked: [NessaQuestion] = []
  public var hasUndisplayedContent: Bool { truncated || earlier }
  /// The turn the agent is on, or the one it starts next: the others wait behind it.
  var answering: String? {
    (messages.first { $0.status == "running" } ?? messages.first { $0.status == "queued" })?.id
  }
  /// Whether a message sent now goes into the running turn. Behind one that waits, or an ask of
  /// the agent's, it waits its turn, so nothing written later overtakes it.
  var takesJoining: Bool {
    messages.contains { $0.status == "running" } && !messages.contains { $0.status == "queued" }
      && reviews.isEmpty && questions.isEmpty
  }
  public let interactionViewError: String?
  public let runtime: NessaRuntime?
  /// How the chat runs and may be changed to run; nil when the gateway doesn't say.
  public var run: ChatRun? = nil
  /// The gateway's clock when it made this view, which a retry's due time is measured against.
  public var serverNowMs: Double? = nil
  /// Where the agent last ran; nil before it ran anywhere.
  public var lease: ChatLease? = nil
  /// What the chat made, oldest first: the newest version of each.
  public var artifacts: [ChatArtifact] = []

  /// `reviews` defaults to the entries `permissions` would be listed by, as a view whose
  /// reviews were all read.
  public init(
    conversationId: String, messages: [NessaTurn], permissions: [NessaPermission],
    truncated: Bool, interactionViewError: String?, runtime: NessaRuntime?,
    reviews: [NessaReviewEntry]? = nil, earlier: Bool = false
  ) {
    self.conversationId = conversationId
    self.messages = messages
    self.reviews = reviews ?? permissions.map(NessaReviewEntry.init)
    self.permissions = permissions
    self.truncated = truncated
    self.earlier = earlier
    self.interactionViewError = interactionViewError
    self.runtime = runtime
  }

  /// The gateway's `permissions` are the review entries; nothing it sends is a full review.
  private enum CodingKeys: String, CodingKey {
    case conversationId = "sessionId", messages, reviews = "permissions", truncated, earlier, interactionViewError,
      runtime, serverNowMs, tools, plan, questions, lease, artifacts
  }
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    conversationId = try container.decode(String.self, forKey: .conversationId)
    messages = try container.decode([NessaTurn].self, forKey: .messages)
    reviews = try container.decode([NessaReviewEntry].self, forKey: .reviews)
    permissions = []
    truncated = try container.decode(Bool.self, forKey: .truncated)
    earlier = try container.decodeIfPresent(Bool.self, forKey: .earlier) ?? false
    interactionViewError = try container.decodeIfPresent(
      String.self, forKey: .interactionViewError)
    runtime = try container.decodeIfPresent(NessaRuntime.self, forKey: .runtime)
    serverNowMs = try container.decodeIfPresent(Double.self, forKey: .serverNowMs)
    run = try? ChatRun(from: decoder)
    plan = try container.decodeIfPresent(NessaPlan.self, forKey: .plan)
    questions = try container.decodeIfPresent([NessaQuestionEntry].self, forKey: .questions) ?? []
    lease = try container.decodeIfPresent(ChatLease.self, forKey: .lease)
    artifacts = (try container.decodeIfPresent([Lossy<ChatArtifact>].self, forKey: .artifacts) ?? [])
      .compactMap(\.value)
    let tools = try container.decodeIfPresent([NessaTool].self, forKey: .tools) ?? []
    messages = NessaTurn.giving(tools, to: messages)
  }
  /// Written as the gateway sends it, so a saved view reads back the same way: a review's
  /// content is never kept, since it may be answered by the time the view is read again.
  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(conversationId, forKey: .conversationId)
    try container.encode(messages, forKey: .messages)
    try container.encode(reviews, forKey: .reviews)
    try container.encode(truncated, forKey: .truncated)
    try container.encode(earlier, forKey: .earlier)
    try container.encodeIfPresent(interactionViewError, forKey: .interactionViewError)
    try container.encodeIfPresent(runtime, forKey: .runtime)
    try container.encodeIfPresent(serverNowMs, forKey: .serverNowMs)
    try run?.encode(to: encoder)
    try container.encodeIfPresent(plan, forKey: .plan)
    try container.encode(questions, forKey: .questions)
    try container.encodeIfPresent(lease, forKey: .lease)
    try container.encode(artifacts, forKey: .artifacts)
    try container.encode(messages.flatMap { $0.tools ?? [] }, forKey: .tools)
  }
}

/// One review waiting in a chat, as its view lists it: the review's own key (new for every
/// review opened), who asked, and the start of the tool's name.
public struct NessaReviewEntry: Codable, Sendable, Equatable {
  public let review: String
  /// `harness` for the agent, `mcpApp` for an MCP App.
  public let origin: String
  public let toolName: String
  private enum CodingKeys: String, CodingKey { case review = "reviewId", origin, toolName }
  public init(review: String, origin: String, toolName: String) {
    self.review = review
    self.origin = origin
    self.toolName = toolName
  }
  /// The entry a view lists `permission` by.
  init(_ permission: NessaPermission) {
    self.init(review: permission.review, origin: "harness", toolName: permission.toolName)
  }
}

public struct NessaTurn: Codable, Identifiable, Sendable, Equatable {
  public var id: String { executionId }
  public let executionId: String
  public var userText: String
  public var status: String
  public var error: String?
  public var parts: [NessaPart]
  public var attachments: [NessaStoredAttachment]? = nil
  public var files: [NessaFileAttachment]? = nil
  public var uploads: [NessaUploadedFile]? = nil
  /// The calls the turn's `tool` parts name. The gateway lists them beside the turns; each turn
  /// is given its own as it is read.
  public var tools: [NessaTool]? = nil
  /// Where the first listed part starts in the whole turn, when the view begins partway
  /// through it. The person's message and the parts before it are read as earlier.
  public var startsAt: NessaPartPosition? = nil
  /// The turn this one carries on, for a turn the gateway sent again.
  public var resumedFrom: String? = nil
  /// How many tries came before this one in its chain, for a turn the gateway sent again.
  public var resumeAttempt: Int? = nil
  /// This turn ended and the gateway's retry loop will send it again by itself.
  public var retryOwed: Bool? = nil
  /// When the gateway's next retry is due, on the gateway's clock (`serverNowMs`).
  public var retryAtMs: Double? = nil
  /// The running turn this message joined; that turn's reply answers it.
  public var steeringTarget: String? = nil
  /// How many of that turn's events came before this message: a part at this offset or later
  /// came after it.
  public var steeringOffset: Int? = nil
  /// The chat whose agent wrote this message; none for the person's own.
  public var agent: NessaAgentSource? = nil
  private enum CodingKeys: String, CodingKey {
    case executionId = "turnId", userText, status, error, parts, attachments, files, uploads
    case startsAt, resumedFrom, resumeAttempt, retryOwed, retryAtMs, tries
    case steeringTarget, steeringOffset, agent
  }
  /// `turns`, each with those of `tools` it called.
  static func giving(_ tools: [NessaTool], to turns: [NessaTurn]) -> [NessaTurn] {
    guard !tools.isEmpty else { return turns }
    let own = Dictionary(grouping: tools, by: \.executionId)
    return turns.map {
      var turn = $0
      turn.tools = own[turn.executionId]
      return turn
    }
  }
  /// Join only adjacent fragments carrying the same provider message identity.
  public var bubbles: [String] { displayBubbles.map(\.text) }
  /// Whether the agent's reply is still to come: the turn runs, or waits for the agent to
  /// start (a cold start can take a while), so the chat shows it typing either way.
  public var awaitsReply: Bool { status == "running" || status == "queued" }
  /// The person stopped it.
  public var stopped: Bool { status == "cancelled" && error == nil }
  /// Whether the turn has anything to draw: a message of its own, a step its agent took, a reply
  /// still to come, or what went wrong with it.
  public func showsSomething(messages: Int, retrying: Bool) -> Bool {
    messages > 0 || joined.contains(where: \.hasPersonContent) || awaitsReply || stopped || error != nil || retrying || !runs.isEmpty
  }
  /// The tries this turn shows, oldest first: more than one when the gateway's tries of one
  /// message are folded into it.
  public var tries: [String]? = nil
  /// The messages that joined this turn while it ran, oldest first. Never on the wire: the
  /// gateway lists each as a turn of its own.
  public var joined: [NessaTurn] = []
  /// Every execution whose content this turn shows.
  public var executions: [String] { tries ?? [executionId] }
  /// The agent's messages in the turn, in order, without the steps between them (`entries`).
  public var displayBubbles: [MessageFragment] {
    entries.compactMap {
      if case .message(let fragment) = $0 { return fragment }
      return nil
    }
  }
}

public struct NessaPart: Codable, Sendable, Equatable {
  public let offset: Int
  public let kind: String
  public let text: String
  public let messageId: String?
  /// The call a `tool` part stands for, one of its turn's `tools`.
  public var toolId: String? = nil
  /// The try this part came from, set when its turn was folded from several tries. Never on
  /// the wire: a part listed in its own turn belongs to that turn.
  public var execution: String? = nil
  private enum CodingKeys: String, CodingKey { case offset, kind, text, messageId, toolId }
}

public struct NessaPermission: Codable, Identifiable, Sendable, Equatable, Hashable {
  public var id: String { executionId + ":" + permissionId }
  /// The key the view lists it under; an answer names it.
  public let review: String
  public let executionId: String
  public let permissionId: String
  public let title: String
  public let toolName: String
  public let argumentsJson: String
  public let options: [Option]
  /// `tool` to run one, `message` for an app to send one as the person.
  public var ask: String? = nil
  public var deadline: Deadline? = nil
  public var browser: Browser? = nil
  public var publish: Publish? = nil
  public var push: Push? = nil
  /// The agent's own question this stands for, which no review of the gateway is.
  public var owner: OwnerAsk? = nil
  private enum CodingKeys: String, CodingKey {
    case review = "reviewId", executionId = "turnId", permissionId, title, toolName
    case argumentsJson, options, ask, deadline, browser, publish, push
  }
  public struct Option: Codable, Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let label: String
    public let effect: String
    /// Choosing it is remembered past this one request.
    public var remembers: Bool? = nil
  }
}

public struct NessaRuntime: Codable, Sendable, Equatable {
  public let agent: String
  public var model: String? = nil
  /// The folder on the computer it works in.
  public var workspace: String? = nil
}

public struct MessageFragment: Identifiable, Sendable, Equatable {
  /// Each part's name, `execution:offset`, oldest first. The gateway's offset of a part within
  /// its execution never changes, so a saved anchor finds its fragment however much of the
  /// chat is read or folded in front of it.
  public var anchors: [String]
  public var text: String
  /// The fragment's name in this snapshot: its oldest part's anchor. Reading an earlier part
  /// of the same message can change it, so nothing is saved under it alone.
  public var id: String { anchors[0] }
  public static func anchor(execution: String, offset: Int) -> String {
    "\(execution):\(offset)"
  }
}
