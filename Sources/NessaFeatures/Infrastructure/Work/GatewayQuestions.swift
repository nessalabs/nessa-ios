import Foundation

extension NessaGatewayClient: QuestionAnswering {
  public func question(_ question: String, conversationID: String) async throws -> NessaQuestion {
    struct Range: Encodable {
      let sessionId: String
      let questionSetId: String
      let offset: Int
      let maxBytes: Int
    }
    let read: NessaQuestion = try await readWaiting { offset, maxBytes in
      try await self.workRequest(
        "questions.read",
        params: Range(
          sessionId: conversationID, questionSetId: question, offset: offset, maxBytes: maxBytes))
    }
    guard read.question == question else { throw NessaGatewayError.invalidFrame }
    return read
  }

  public func answer(
    _ question: NessaQuestion, choices: [NessaQuestionChoice], conversationID: String
  ) async throws {
    struct Answer: Encodable {
      let sessionId: String
      let turnId: String
      let questionSetId: String
      let questionId: String
      let choices: [NessaQuestionChoice]
      var requestId: String?
    }
    struct Taken: Decodable {}
    let _: Taken = try await workAction(
      "questions.answer",
      Answer(
        sessionId: conversationID, turnId: question.executionId,
        questionSetId: question.question, questionId: question.questionId, choices: choices)
    ) { $0.requestId = $1 }
  }

  public func answer(_ ask: OwnerAsk, label: String, conversationID: String) async throws {
    struct Message: Encodable {
      let sessionId: String
      let turnId: String
      let text: String
      let ifAskId: String
      let attachments: [String] = []
      let files: [String] = []
      var requestId: String?
    }
    struct Taken: Decodable {}
    let _: Taken = try await workAction(
      "sessions.send",
      Message(
        sessionId: conversationID, turnId: MessageCommandIdentity().executionID, text: label,
        ifAskId: ask.askId)
    ) { $0.requestId = $1 }
  }

  public func give(_ freedom: AgentFreedom, conversationID: String) async throws {
    try await GatewayWorkStarting(client: self).setFreedom(freedom, in: conversationID)
  }
}
