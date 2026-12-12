import Foundation

/// The answers being given to a decision's questions, one tab per question. Choosing only
/// selects; nothing is sent until every question has an answer and the person submits.
public struct NessaDecisionForm: Equatable, Sendable {
  public typealias Question = NessaDecision.Question

  public let questions: [Question]
  /// The question in view.
  public private(set) var tab = 0
  /// The chosen choice's id, by question id.
  public private(set) var answers: [Question.ID: NessaDecision.Choice.ID] = [:]

  public init(questions: [Question]) {
    self.questions = questions
  }

  /// A single question needs no tabs: it reads as it always has.
  public var showsTabs: Bool { questions.count > 1 }

  /// Each tab's label: the question's short header, else its place in the form.
  public var tabLabels: [String] {
    questions.enumerated().map { index, question in question.header ?? "Question \(index + 1)" }
  }

  public var current: Question? { questions.indices.contains(tab) ? questions[tab] : nil }

  public func isAnswered(_ index: Int) -> Bool {
    questions.indices.contains(index) && answers[questions[index].id] != nil
  }

  /// The tabs whose question has an answer.
  public var answeredTabs: Set<Int> { Set(questions.indices.filter(isAnswered)) }

  public func selection(at index: Int) -> NessaDecision.Choice.ID? {
    questions.indices.contains(index) ? answers[questions[index].id] : nil
  }

  /// Every question answered: the form can be sent.
  public var canSubmit: Bool { !questions.isEmpty && questions.indices.allSatisfy(isAnswered) }

  /// What is sent, one option per question in question order; nil until every question is
  /// answered.
  public var submission: [NessaPermission.Option]? {
    guard canSubmit else { return nil }
    return questions.compactMap { question in
      question.choices.first { $0.id == answers[question.id] }?.option
    }
  }

  public mutating func show(tab index: Int) {
    guard questions.indices.contains(index) else { return }
    tab = index
  }

  /// Chooses `choiceID` for the question at `index`, then moves on to the next question still
  /// unanswered (after this one, wrapping), so a form is answered tab by tab. Once all are
  /// answered the tab stays put.
  public mutating func select(_ choiceID: NessaDecision.Choice.ID, at index: Int) {
    guard questions.indices.contains(index),
      questions[index].choices.contains(where: { $0.id == choiceID })
    else { return }
    answers[questions[index].id] = choiceID
    let count = questions.count
    let order = (1...count).map { (index + $0) % count }
    if let next = order.first(where: { !isAnswered($0) }) { tab = next }
  }
}
