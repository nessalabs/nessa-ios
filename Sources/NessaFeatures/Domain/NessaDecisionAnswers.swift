import Foundation

/// The answers being given to a decision's questions. Choosing only records; nothing is sent
/// until every question has an answer and the person submits.
public struct NessaDecisionAnswers: Equatable, Sendable {
  public typealias Question = NessaDecision.Question

  public let questions: [Question]
  /// The chosen choice's id, by question id.
  public private(set) var chosen: [Question.ID: NessaDecision.Choice.ID] = [:]

  public init(questions: [Question]) {
    self.questions = questions
  }

  public func isAnswered(_ index: Int) -> Bool {
    questions.indices.contains(index) && chosen[questions[index].id] != nil
  }

  /// The questions, by place, that have an answer.
  public var answered: Set<Int> { Set(questions.indices.filter(isAnswered)) }

  public func selection(at index: Int) -> NessaDecision.Choice.ID? {
    questions.indices.contains(index) ? chosen[questions[index].id] : nil
  }

  /// Every question answered: the form can be sent.
  public var canSubmit: Bool { !questions.isEmpty && questions.indices.allSatisfy(isAnswered) }

  /// What is sent, one option per question in question order; nil until every question is
  /// answered.
  public var submission: [NessaPermission.Option]? {
    guard canSubmit else { return nil }
    return questions.compactMap { question in
      question.choices.first { $0.id == chosen[question.id] }?.option
    }
  }

  /// Records `choiceID` for the question at `index`; returns whether it was one of its choices.
  @discardableResult
  public mutating func select(_ choiceID: NessaDecision.Choice.ID, at index: Int) -> Bool {
    guard questions.indices.contains(index),
      questions[index].choices.contains(where: { $0.id == choiceID })
    else { return false }
    chosen[questions[index].id] = choiceID
    return true
  }
}
