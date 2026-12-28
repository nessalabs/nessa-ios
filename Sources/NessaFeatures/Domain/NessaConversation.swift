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
  private enum CodingKeys: String, CodingKey {
    case conversationId = "sessionId", title, preview, updatedAtMs, running
    case channelId = "projectId"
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
  public let reviews: [NessaReviewEntry]
  /// The listed reviews this phone has read in full, in the order `reviews` lists them. A
  /// review not read yet, or answered between the two reads, is not here.
  public var permissions: [NessaPermission]
  public var truncated: Bool
  /// Older turns, or the start of the first turn listed, came before this view. They are read
  /// a page at a time with `sessions.getEarlier` as the reader scrolls back.
  public var earlier: Bool
  public var hasUndisplayedContent: Bool { truncated || earlier }
  public let interactionViewError: String?
  public let runtime: NessaRuntime?
  /// How the chat runs and may be changed to run; nil when the gateway doesn't say.
  public var run: ChatRun? = nil
  /// The gateway's clock when it made this view, which a retry's due time is measured against.
  public var serverNowMs: Double? = nil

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
      runtime, serverNowMs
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
  private enum CodingKeys: String, CodingKey {
    case executionId = "turnId", userText, status, error, parts, attachments, files, uploads
    case startsAt, resumedFrom, resumeAttempt, retryOwed, retryAtMs, tries
  }
  /// Join only adjacent fragments carrying the same provider message identity.
  public var bubbles: [String] { displayBubbles.map(\.text) }
  /// Whether the agent's reply is still to come: the turn runs, or waits for the agent to
  /// start (a cold start can take a while), so the chat shows it typing either way.
  public var awaitsReply: Bool { status == "running" || status == "queued" }
  /// Whether the turn has anything to draw: a message of its own, a reply still to come, or
  /// what went wrong with it.
  public func showsSomething(messages: Int, retrying: Bool) -> Bool {
    messages > 0 || awaitsReply || error != nil || retrying
  }
  /// The tries this turn shows, oldest first: more than one when the gateway's tries of one
  /// message are folded into it.
  public var tries: [String]? = nil
  /// Every execution whose content this turn shows.
  public var executions: [String] { tries ?? [executionId] }
  /// The turn's text, joined where adjacent text parts of one try carry the same provider
  /// message. Each fragment is named by its parts' anchors, which no reading renames.
  public var displayBubbles: [MessageFragment] {
    var order: [String: Int] = [:]
    for part in parts where order[part.execution ?? executionId] == nil {
      order[part.execution ?? executionId] = order.count
    }
    let sorted = parts.sorted {
      let left = order[$0.execution ?? executionId] ?? 0
      let right = order[$1.execution ?? executionId] ?? 0
      return left != right ? left < right : $0.offset < $1.offset
    }
    var result: [MessageFragment] = []
    var previous: NessaPart?
    for part in sorted {
      let execution = part.execution ?? executionId
      guard part.kind == "text" || part.kind == "local_notice" else {
        previous = nil
        continue
      }
      let anchor = MessageFragment.anchor(execution: execution, offset: part.offset)
      if part.kind == "text", let identity = part.messageId, let before = previous,
        before.messageId == identity, before.kind == "text",
        (before.execution ?? executionId) == execution, !result.isEmpty
      {
        result[result.count - 1].text += part.text
        result[result.count - 1].anchors.append(anchor)
      } else {
        result.append(MessageFragment(anchors: [anchor], text: part.text))
      }
      previous = part
    }
    // A reply whose first words are only spacing so far has nothing to show yet: it would be
    // an empty bubble flashing in where the typing bubble was.
    return result.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  }
}

public struct NessaPart: Codable, Sendable, Equatable {
  public let offset: Int
  public let kind: String
  public let text: String
  public let messageId: String?
  /// The try this part came from, set when its turn was folded from several tries. Never on
  /// the wire: a part listed in its own turn belongs to that turn.
  public var execution: String? = nil
  private enum CodingKeys: String, CodingKey { case offset, kind, text, messageId }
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
  private enum CodingKeys: String, CodingKey {
    case review = "reviewId", executionId = "turnId", permissionId, title, toolName
    case argumentsJson, options
  }
  public struct Option: Codable, Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let label: String
    public let effect: String
  }
}

public struct NessaRuntime: Codable, Sendable, Equatable {
  public let agent: String
  public var model: String? = nil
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
