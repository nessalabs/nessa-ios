import Foundation
import SwiftUI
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

// MARK: - Domain answers

@Test func decisionAnswersSubmitOnlyOnceEveryQuestionIsAnswered() {
  var answers = NessaDecisionAnswers(questions: threeQuestions)
  #expect(!answers.canSubmit && answers.submission == nil)
  answers.select("production", at: 0)
  answers.select("no", at: 2)
  #expect(answers.answered == [0, 2])
  #expect(!answers.canSubmit && answers.submission == nil)
  answers.select("tonight", at: 1)
  #expect(answers.canSubmit)
  #expect(answers.submission?.map(\.id) == ["production", "tonight", "no"])
}

@Test func decisionAnswersChangingOneKeepsTheOthers() {
  var answers = NessaDecisionAnswers(questions: threeQuestions)
  answers.select("staging", at: 0)
  answers.select("now", at: 1)
  answers.select("yes", at: 2)
  answers.select("production", at: 0)
  #expect(answers.selection(at: 0) == "production")
  #expect(answers.submission?.map(\.id) == ["production", "now", "yes"])
}

@Test func decisionAnswersIgnoreUnknownChoicesAndQuestions() {
  var answers = NessaDecisionAnswers(questions: threeQuestions)
  let wrongChoice = answers.select("tonight", at: 0)
  let wrongQuestion = answers.select("staging", at: 7)
  #expect(!wrongChoice && !wrongQuestion)
  #expect(answers.chosen.isEmpty)
  #expect(!NessaDecisionAnswers(questions: []).canSubmit)
}

// MARK: - Presentation form (tabs)

@Test func decisionFormWithOneQuestionShowsNoTabs() {
  let permission = NessaPermission(
    review: "r1", executionId: "e1", permissionId: "p1", title: "Ship it?", toolName: "shell",
    argumentsJson: "", options: [
      .init(id: "allow", label: "Allow", effect: "allow"),
      .init(id: "deny", label: "Deny", effect: "deny"),
    ])
  let decision = NessaDecision.from(permission: permission, fallbackBackground: nil)
  var form = DecisionFormModel(questions: decision.questions)

  #expect(decision.questions.count == 1)
  #expect(decision.questions[0].prompt == "Ship it?")
  #expect(!form.showsTabs)

  form.select("deny", at: 0)
  #expect(form.tab == 0)
  #expect(form.answers.submission == [permission.options[1]])
}

@Test func decisionFormWithSeveralQuestionsShowsLabelledTabs() {
  let form = DecisionFormModel(questions: threeQuestions)
  #expect(form.showsTabs)
  #expect(form.tabLabels == ["Where", "When", "Question 3"])
  #expect(form.tab == 0 && form.current?.id == "env")
}

@Test func decisionFormAnswerAdvancesToNextUnansweredTab() {
  var form = DecisionFormModel(questions: threeQuestions)
  form.select("production", at: 0)
  #expect(form.tab == 1)

  // Answering the last question first wraps back to the one still open.
  form.show(tab: 2)
  form.select("no", at: 2)
  #expect(form.tab == 1)

  // All answered: the tab stays put, also when an answer is changed.
  form.select("tonight", at: 1)
  #expect(form.tab == 1)
  form.show(tab: 0)
  form.select("staging", at: 0)
  #expect(form.tab == 0)

  // An unknown choice or tab changes nothing.
  form.select("nope", at: 2)
  form.show(tab: 9)
  #expect(form.tab == 0)
}

@MainActor @Test func aChoiceSaysItsCostThenWhatSpeaksForAndAgainstIt() {
  let choice = NessaDecision.Choice(
    id: "a", label: "A", consequence: nil, undo: .easy, effort: .small, pros: ["Fast"],
    cons: ["Rough"], option: .init(id: "a", label: "A", effect: "allow"))
  #expect(
    DecisionOptionsSheet.notes(on: choice) == ["Easy to undo, Small effort", "+ Fast", "− Rough"])
}

@MainActor @Test func decisionSheetSubmitReadsSubmit() {
  #expect(DecisionOptionsSheet.submitTitle == "Submit")
}

// MARK: - Submit path

/// One question answered in the sheet sends that permission's chosen option for its chat: the
/// same `answer(_:option:in:)` the detail view's `onAnswer` calls.
@Test @MainActor func singleQuestionSubmissionAnswersThePermissionInItsChat() async throws {
  let model = MessagesViewModel(
    service: MessagingService(repository: MockRepository()), credentials: InMemoryCredentialStore(),
    preferences: InMemoryChatPreferences())
  await model.connect(address: "mock://one", credential: "", instance: "phone")
  let id = "00000000-0000-4000-8000-000000000002"
  await model.refresh(id)
  let permission = try #require(model.views[id]?.permissions.first)
  let allow = try #require(permission.options.first { $0.effect == "allow" })

  let decision = NessaDecision.from(permission: permission, fallbackBackground: nil)
  var form = DecisionFormModel(questions: decision.questions)
  form.select(allow.id, at: 0)
  let submission = try #require(form.answers.submission)
  #expect(submission == [allow])

  await model.answer(permission, option: try #require(submission.first), in: id)
  #expect(model.views[id]?.permissions.isEmpty == true)
}

// MARK: - Keyboard on route changes

@Test func routeChangesDismissTheKeyboardExceptIntoAComposingChat() throws {
  let gateway = try #require(GatewayID(rawValue: "gw-1"))
  let chat = GatewayItemID(gateway: gateway, raw: "c1")
  #expect(NessaRoute.dismissesKeyboard(from: [], to: [.decisions]))
  #expect(NessaRoute.dismissesKeyboard(from: [.decisions], to: []))
  #expect(NessaRoute.dismissesKeyboard(from: [], to: [.chat(id: chat, focusComposer: false)]))
  #expect(!NessaRoute.dismissesKeyboard(from: [], to: [.chat(id: chat, focusComposer: true)]))
  #expect(!NessaRoute.dismissesKeyboard(from: [.agents], to: [.agents]))
  // Home sent with the keyboard up: the chat it turns into takes the keyboard over, so the
  // route change leaves it up. Sent with it down, there is nothing to keep.
  #expect(
    !NessaRoute.dismissesKeyboard(
      from: [], to: [.chat(id: chat, focusComposer: true, inPlace: true)]))
  #expect(
    NessaRoute.dismissesKeyboard(
      from: [], to: [.chat(id: chat, focusComposer: false, inPlace: true)]))
}

// MARK: - A chat started on Home opens in place

@Test func onlyAChatStartedOnHomeOpensWithoutTheStacksSlide() throws {
  let gateway = try #require(GatewayID(rawValue: "gw-1"))
  let chat = GatewayItemID(gateway: gateway, raw: "c1")
  let started = NessaRoute.chat(id: chat, focusComposer: false, inPlace: true)
  let opened = NessaRoute.chat(id: chat, focusComposer: false)
  #expect(NessaRoute.opensInPlace(from: [], to: [started]))
  #expect(NessaRoute.transaction(from: [], to: [started]).disablesAnimations)
  // An existing chat opened from the sidebar, or any deeper push or pop, slides as usual.
  #expect(!NessaRoute.opensInPlace(from: [], to: [opened]))
  #expect(!NessaRoute.transaction(from: [], to: [opened]).disablesAnimations)
  #expect(!NessaRoute.opensInPlace(from: [.agents], to: [.agents, started]))
  #expect(!NessaRoute.opensInPlace(from: [started], to: []))
  #expect(!NessaRoute.opensInPlace(from: [], to: [.decisions]))
}
