import Foundation

/// One tool call of a turn, as the gateway's view lists it. The turn's part of kind `tool` says
/// where in the turn it came; this says what it did and how it stands.
public struct NessaTool: Codable, Identifiable, Sendable, Equatable {
  public var id: String { executionId + ":" + toolId }
  public let executionId: String
  public let toolId: String
  public let title: String
  /// What the call does, in the gateway's words: `read`, `edit`, `search`, `fetch`, `execute`,
  /// `think`, `delete`, `move`, `switch_mode`, `other`, or empty while the agent hasn't said.
  public var kind = ""
  public var status = "completed"
  /// What the call answered, bounded by the gateway.
  public var details = ""
  /// The call's input as one JSON object, or empty.
  public var input = ""
  public var mcp: MCP? = nil
  public var startedAtMs: Double? = nil
  public var endedAtMs: Double? = nil
  public var changes: [Change]? = nil
  /// More files changed than `changes` lists.
  public var changesCut: Bool? = nil
  /// What a helper agent did inside this call.
  public var steps: [Inner]? = nil
  /// It runs on after its turn ends.
  public var backgroundTaskId: String? = nil

  public struct MCP: Codable, Sendable, Equatable {
    public let server: String
    public let tool: String
    public var argumentsJson: String? = nil
    public init(server: String, tool: String, argumentsJson: String? = nil) {
      self.server = server
      self.tool = tool
      self.argumentsJson = argumentsJson
    }
  }
  /// One file the call changed. `before` is absent where the agent didn't say.
  public struct Change: Codable, Sendable, Equatable {
    public let path: String
    public var before: String? = nil
    public let after: String
    public var cut = false
    public init(path: String, before: String? = nil, after: String, cut: Bool = false) {
      self.path = path
      self.before = before
      self.after = after
      self.cut = cut
    }
  }
  public struct Inner: Codable, Sendable, Equatable {
    public let toolId: String
    public let title: String
    public var kind = ""
    public var status = "completed"
    public var startedAtMs: Double? = nil
    public var endedAtMs: Double? = nil
    public init(
      toolId: String, title: String, kind: String = "", status: String = "completed",
      startedAtMs: Double? = nil, endedAtMs: Double? = nil
    ) {
      self.toolId = toolId
      self.title = title
      self.kind = kind
      self.status = status
      self.startedAtMs = startedAtMs
      self.endedAtMs = endedAtMs
    }
  }

  private enum CodingKeys: String, CodingKey {
    case executionId = "turnId", toolId, title, kind, status, details, input, mcp, startedAtMs
    case endedAtMs, changes, changesCut, steps, backgroundTaskId
  }

  public init(
    executionId: String, toolId: String, title: String, kind: String = "",
    status: String = "completed", details: String = "", input: String = "", mcp: MCP? = nil,
    startedAtMs: Double? = nil, endedAtMs: Double? = nil, changes: [Change]? = nil,
    steps: [Inner]? = nil
  ) {
    self.executionId = executionId
    self.toolId = toolId
    self.title = title
    self.kind = kind
    self.status = status
    self.details = details
    self.input = input
    self.mcp = mcp
    self.startedAtMs = startedAtMs
    self.endedAtMs = endedAtMs
    self.changes = changes
    self.steps = steps
  }
}

/// The plan an agent follows in a chat, as it last set it.
public struct NessaPlan: Codable, Sendable, Equatable {
  /// The call that set it: a new one is a new version of the plan.
  public let version: String
  public let executionId: String
  public let steps: [Step]
  /// The plan's turn, or a later one, still runs.
  public let running: Bool

  public struct Step: Codable, Sendable, Equatable {
    public enum Status: String, Codable, Sendable {
      case pending, running = "in_progress", done, failed, skipped
      /// A word this phone doesn't know reads as not done, so a newer computer's plan never
      /// keeps the chat from opening.
      public init(from decoder: any Decoder) throws {
        let word = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: word) ?? .pending
      }
    }
    public let text: String
    public let status: Status
    /// Why it failed or was skipped.
    public var note: String? = nil
    public init(text: String, status: Status, note: String? = nil) {
      self.text = text
      self.status = status
      self.note = note
    }
  }
  private enum CodingKeys: String, CodingKey {
    case version, executionId = "turnId", steps, running
  }
  public init(version: String, executionId: String, steps: [Step], running: Bool) {
    self.version = version
    self.executionId = executionId
    self.steps = steps
    self.running = running
  }

  /// The step the plan stands at: the one being worked on, else the next one to do, else its last.
  public var current: Step? {
    steps.first { $0.status == .running } ?? steps.first { $0.status == .pending } ?? steps.last
  }
  /// How many steps are behind it, done or not.
  public var settled: Int { steps.count { $0.status != .pending && $0.status != .running } }
}
