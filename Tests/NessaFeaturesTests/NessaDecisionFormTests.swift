import Foundation
import Testing

@testable import NessaFeatures

private func choice(_ id: String, effect: String = "allow") -> NessaDecision.Choice {
  NessaDecision.Choice(
    id: id, label: id.capitalized, consequence: nil, undo: nil, effort: nil, pros: [], cons: [],
    option: .init(id: id, label: id.capitalized, effect: effect))
}

private func question(_ id: String, header: String? = nil, _ choices: [String])
  -> NessaDecision.Question
{
  NessaDecision.Question(
    id: id, header: header, prompt: "\(id)?", choices: choices.map { choice($0) })
}

private let threeQuestions = [
  question("env", header: "Where", ["staging", "production"]),
  question("when", header: "When", ["now", "tonight"]),
  question("notify", ["yes", "no"]),
]

@Test func decisionFormWithOneQuestionShowsNoTabs() {
  let permission = NessaPermission(
    review: "r1", executionId: "e1", permissionId: "p1", title: "Ship it?", toolName: "shell",
    argumentsJson: "", options: [
      .init(id: "allow", label: "Allow", effect: "allow"),
      .init(id: "deny", label: "Deny", effect: "deny"),
    ])
  let decision = NessaDecision.from(permission: permission, fallbackBackground: nil)
  var form = NessaDecisionForm(questions: decision.questions)

  #expect(decision.questions.count == 1)
  #expect(decision.questions[0].prompt == "Ship it?")
  #expect(!form.showsTabs)
  #expect(!form.canSubmit && form.submission == nil)

  form.select("deny", at: 0)
  #expect(form.tab == 0)
  #expect(form.canSubmit)
  #expect(form.submission?.map(\.id) == ["deny"])
}

@Test func decisionFormWithSeveralQuestionsShowsLabelledTabs() {
  let form = NessaDecisionForm(questions: threeQuestions)
  #expect(form.showsTabs)
  #expect(form.tabLabels == ["Where", "When", "Question 3"])
  #expect(form.tab == 0 && form.current?.id == "env")
  #expect(form.answeredTabs.isEmpty)
}

@Test func decisionFormAnswerAdvancesToNextUnansweredTab() {
  var form = NessaDecisionForm(questions: threeQuestions)
  form.select("production", at: 0)
  #expect(form.tab == 1)
  #expect(form.isAnswered(0) && !form.isAnswered(1))

  // Answering the last question first wraps back to the one still open.
  form.show(tab: 2)
  form.select("no", at: 2)
  #expect(form.tab == 1)
  #expect(form.answeredTabs == [0, 2])
  #expect(!form.canSubmit && form.submission == nil)

  form.select("tonight", at: 1)
  #expect(form.tab == 1)
  #expect(form.canSubmit)
  #expect(form.submission?.map(\.id) == ["production", "tonight", "no"])
}

@Test func decisionFormChangingAnAnswerKeepsOthersAndStaysComplete() {
  var form = NessaDecisionForm(questions: threeQuestions)
  form.select("staging", at: 0)
  form.select("now", at: 1)
  form.select("yes", at: 2)
  form.show(tab: 0)
  form.select("production", at: 0)
  #expect(form.tab == 0)
  #expect(form.selection(at: 0) == "production")
  #expect(form.submission?.map(\.id) == ["production", "now", "yes"])
}

@Test func decisionFormIgnoresUnknownChoicesAndTabs() {
  var form = NessaDecisionForm(questions: threeQuestions)
  form.select("tonight", at: 0)
  form.select("staging", at: 7)
  form.show(tab: 9)
  #expect(form.answers.isEmpty && form.tab == 0)
  #expect(!NessaDecisionForm(questions: []).canSubmit)
}

@MainActor @Test func decisionSheetSubmitReadsSubmit() {
  #expect(DecisionOptionsSheet.submitTitle == "Submit")
}
