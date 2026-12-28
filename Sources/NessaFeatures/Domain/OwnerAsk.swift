import Foundation

/// A decision an agent put to the person. Its chat's row in the list carries it until the person
/// says anything in the chat; answering is saying the label of a choice.
public struct OwnerAsk: Codable, Equatable, Hashable, Sendable {
  public struct Choice: Codable, Equatable, Hashable, Sendable {
    public let label: String
    public let consequence: String
    public var undo: NessaDecision.Choice.Undo? = nil
    public var effort: NessaDecision.Choice.Effort? = nil
    public var pros: [String]? = nil
    public var cons: [String]? = nil
    /// What the computer has to pick with it. The phone can't, so it doesn't offer the choice.
    public var picks: String? = nil
  }
  /// The first choice also gives the chat's agent this much freedom.
  public struct Access: Codable, Equatable, Hashable, Sendable {
    public let mode: AgentFreedom
    /// What the agent may then do, in plain words.
    public let grants: [String]
  }
  public let askId: String
  public let question: String
  public let choices: [Choice]
  public let recommended: Int
  public let reason: String
  public var summary: String? = nil
  public var background: String? = nil
  public var steps: [String]? = nil
  public var access: Access? = nil
  public var shownAtMs: Double? = nil
  public var screeningDeadlineMs: Double? = nil

  /// Nessa still looks whether it can answer this itself, so the person isn't asked yet.
  public var screening: Bool { screeningDeadlineMs != nil && shownAtMs == nil }

  /// The ask as the review every screen that shows one takes; nil while it is screened.
  var permission: NessaPermission? {
    guard !screening else { return nil }
    let offered = choices.indices.filter { choices[$0].picks == nil }
    let shown = OwnerAsk(
      askId: askId, question: question, choices: offered.map { choices[$0] },
      recommended: offered.firstIndex(of: recommended) ?? -1, reason: reason, summary: summary,
      background: background, steps: steps, access: access)
    guard let words = try? JSONEncoder().encode(shown) else { return nil }
    var permission = NessaPermission(
      review: askId, executionId: Self.execution, permissionId: askId, title: question,
      toolName: "", argumentsJson: String(decoding: words, as: UTF8.self),
      options: offered.map {
        .init(id: String($0), label: choices[$0].label, effect: "allow", remembers: false)
      })
    permission.owner = self
    return permission
  }
  /// The freedom `option` needs before it is said.
  func freedom(for option: NessaPermission.Option) -> AgentFreedom? {
    option.id == "0" ? access?.mode : nil
  }

  /// An ask as one of the things waiting in `chat`.
  func waits(in chat: NessaConversation) -> WaitingReviews.Review {
    .init(
      conversationId: chat.id, executionId: Self.execution, permissionId: askId,
      tool: summary ?? reason, title: chat.title)
  }
  private static let execution = "ask"
}

extension NessaConversation {
  /// What the chat's row says waits on the person. The reviews are announced on their own.
  var waits: [WaitingReviews.Review] {
    let asked = ask.flatMap { $0.screening ? nil : $0.waits(in: self) }
    return (asked.map { [$0] } ?? [])
      + (questions ?? []).map {
        .init(
          conversationId: id, executionId: "question", permissionId: $0.question,
          tool: $0.message, title: title)
      }
  }
}
