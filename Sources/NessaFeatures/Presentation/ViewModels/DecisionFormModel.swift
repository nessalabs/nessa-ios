import Foundation

/// The decision sheet's tabbed form: the answers (domain) plus which question's tab is in
/// view. An answer moves on to the next unanswered tab, so a form is answered tab by tab.
struct DecisionFormModel: Equatable {
  typealias Question = NessaDecision.Question

  private(set) var answers: NessaDecisionAnswers
  /// The question in view.
  private(set) var tab = 0

  init(questions: [Question]) {
    answers = NessaDecisionAnswers(questions: questions)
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

  /// Chooses `choiceID` for the question at `index`, then moves on to the next question still
  /// unanswered (after this one, wrapping). Once all are answered the tab stays put.
  mutating func select(_ choiceID: NessaDecision.Choice.ID, at index: Int) {
    guard answers.select(choiceID, at: index) else { return }
    let count = questions.count
    let order = (1...count).map { (index + $0) % count }
    if let next = order.first(where: { !answers.isAnswered($0) }) { tab = next }
  }
}
