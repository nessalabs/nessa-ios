import Foundation

/// A decision's form: the answers (domain) plus which question's tab is in view. An answer is
/// picked first and then gone with, which moves on to the next question still open.
struct DecisionFormModel: Equatable {
  typealias Question = NessaDecision.Question

  private(set) var answers: NessaDecisionAnswers
  /// The question in view.
  private(set) var tab = 0
  /// Whether the agent's recommendation may be gone with unpicked.
  private let suggests: Bool

  init(questions: [Question], suggests: Bool = true) {
    answers = NessaDecisionAnswers(questions: questions)
    self.suggests = suggests
  }

  /// What an answer gives the agent from then on is picked by the person, never by default.
  init(_ decision: NessaDecision) {
    self.init(questions: decision.questions, suggests: decision.grants.isEmpty)
  }

  var questions: [Question] { answers.questions }

  /// A single question needs no tabs: it reads as it always has.
  var showsTabs: Bool { questions.count > 1 }

  /// Each tab's label: the question's short header, else its place in the form.
  var tabLabels: [String] {
    questions.enumerated().map { index, question in question.header ?? "Question \(index + 1)" }
  }

  var current: Question? { questions.indices.contains(tab) ? questions[tab] : nil }

  mutating func show(tab index: Int) {
    guard questions.indices.contains(index) else { return }
    tab = index
  }

  /// The answer picked for the question in view.
  var picked: NessaDecision.Choice.ID? { answers.selection(at: tab) }

  /// The answer the question in view is gone with until one is picked.
  var suggested: NessaDecision.Choice.ID? {
    guard suggests, let current, let index = current.recommendedIndex,
      current.choices.indices.contains(index)
    else { return nil }
    return current.choices[index].id
  }

  /// Picks an answer for the question in view. Nothing is sent and nothing moves.
  mutating func pick(_ choiceID: NessaDecision.Choice.ID) {
    answers.select(choiceID, at: tab)
  }

  /// Goes with the answer picked, or the suggested one, and moves on to the next question still
  /// open (after this one, wrapping). Once none is, returns every answer, to be sent.
  mutating func go() -> [NessaPermission.Option]? {
    guard let choice = picked ?? suggested else { return nil }
    answers.select(choice, at: tab)
    let count = questions.count
    let order = (1...count).map { (tab + $0) % count }
    guard let next = order.first(where: { !answers.isAnswered($0) }) else {
      return answers.submission
    }
    tab = next
    return nil
  }
}
