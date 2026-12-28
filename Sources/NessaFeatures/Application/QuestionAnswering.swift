/// A connection that reads what an agent's waiting question asks and carries the answer. A view
/// lists each question by its key alone.
public protocol QuestionAnswering: Sendable {
  /// The question `question` waiting in `conversationID`. Throws once it no longer waits.
  func question(_ question: String, conversationID: String) async throws -> NessaQuestion
  /// Sends what was chosen.
  func answer(
    _ question: NessaQuestion, choices: [NessaQuestionChoice], conversationID: String
  ) async throws
  /// Says `label` in the chat as the answer to `ask`. Refused once it no longer waits.
  func answer(_ ask: OwnerAsk, label: String, conversationID: String) async throws
  /// Asks for the chat's agent to be given `freedom`. The chat's view says when it has it.
  func give(_ freedom: AgentFreedom, conversationID: String) async throws
}
