/// A connection that reads what an agent's waiting question asks and carries the answer. A view
/// lists each question by its key alone.
public protocol QuestionAnswering: Sendable {
  /// The question `question` waiting in `conversationID`. Throws once it no longer waits.
  func question(_ question: String, conversationID: String) async throws -> NessaQuestion
  /// Sends what was chosen; nil declines, which the agent is told.
  func answer(
    _ question: NessaQuestion, choices: [NessaQuestionChoice]?, conversationID: String
  ) async throws
}
