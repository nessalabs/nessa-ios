/// The chat and turn whose agent wrote a message.
public struct NessaAgentSource: Codable, Sendable, Hashable {
  public let sessionId: String
  public let turnId: String
  public init(sessionId: String, turnId: String) {
    self.sessionId = sessionId
    self.turnId = turnId
  }
}

/// The gateway telling a chat how the turn it gave another chat ended.
public struct ThreadReport: Hashable, Sendable {
  public enum Outcome: String, Sendable {
    case completed, failed, interrupted, cancelled, refused
    case outputLimit = "output_limit"
    case requestLimit = "request_limit"

    /// What the other chat did, after its name.
    public var verb: String {
      switch self {
      case .completed: "responded"
      case .failed: "failed"
      case .interrupted: "was interrupted"
      case .cancelled: "was stopped"
      case .refused: "declined"
      case .outputLimit, .requestLimit: "hit its limit"
      }
    }
  }

  public let chat: String
  public let outcome: Outcome

  /// Reads the first line of a message the gateway says came from that very chat and turn, so
  /// nobody's own words are taken for a report.
  init?(_ text: String, from source: NessaAgentSource) {
    let start =
      "[Thread report] Thread \(source.sessionId) finished the turn you sent it (execution \(source.turnId)): "
    let line = text.prefix { $0 != "\n" }
    guard line.hasPrefix(start), line.hasSuffix("."),
      let outcome = Outcome(rawValue: String(line.dropFirst(start.count).dropLast()))
    else { return nil }
    chat = source.sessionId
    self.outcome = outcome
  }
}

extension NessaTurn {
  /// What its message reports, where no person or agent wrote it.
  public var report: ThreadReport? { agent.flatMap { ThreadReport(userText, from: $0) } }

  /// Whether the turn, a try folded into it or a message that joined it is `execution`.
  public func holds(_ execution: String) -> Bool {
    executions.contains(execution) || joined.contains { $0.executions.contains(execution) }
  }

  /// It is read from its first message on, not only a later stretch of it.
  public var isWhole: Bool { startsAt == nil }
}
