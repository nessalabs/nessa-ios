import Foundation
import NessaDesignSystem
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

  // Leave to run something is never gone with by default.
  #expect(form.suggested == nil && form.go() == nil)
  form.pick("deny")
  #expect(form.picked == "deny")
  #expect(form.go() == [permission.options[1]])
}

@Test func aFormGoesWithTheRecommendedAnswerUntilOneIsPicked() {
  let asked = NessaDecision.Question(
    id: "q", header: nil, prompt: "Which?", choices: [choice("a"), choice("b")],
    recommendedIndex: 1)
  var form = DecisionFormModel(questions: [asked])
  #expect(form.suggested == "b" && form.picked == nil)
  var unpicked = form
  #expect(unpicked.go()?.map(\.id) == ["b"])
  form.pick("a")
  #expect(form.go()?.map(\.id) == ["a"])

  // Where an answer gives the agent more to do from then on, the person picks it.
  var granting = DecisionFormModel(questions: [asked], suggests: false)
  #expect(granting.suggested == nil && granting.go() == nil)
  granting.pick("b")
  #expect(granting.go()?.map(\.id) == ["b"])
}

@Test func decisionFormWithSeveralQuestionsShowsLabelledTabs() {
  let form = DecisionFormModel(questions: threeQuestions)
  #expect(form.showsTabs)
  #expect(form.tabLabels == ["Where", "When", "Question 3"])
  #expect(form.tab == 0 && form.current?.id == "env")
}

@Test func goingWithAnAnswerMovesToTheNextOpenQuestion() {
  var form = DecisionFormModel(questions: threeQuestions)
  // Picking alone moves nothing.
  form.pick("production")
  #expect(form.tab == 0)
  #expect(form.go() == nil && form.tab == 1)

  // Answering the last question first wraps back to the one still open.
  form.show(tab: 2)
  form.pick("no")
  #expect(form.go() == nil && form.tab == 1)

  // The last answer sends them all.
  form.pick("tonight")
  #expect(form.go()?.map(\.id) == ["production", "tonight", "no"])

  // An unknown choice or tab changes nothing.
  form.pick("nope")
  form.show(tab: 9)
  #expect(form.tab == 1 && form.picked == "tonight")
}

@MainActor @Test func aChoiceSaysItsCostThenWhatSpeaksForAndAgainstIt() {
  let choice = NessaDecision.Choice(
    id: "a", label: "A", consequence: nil, undo: .easy, effort: .small, pros: ["Fast"],
    cons: ["Rough"], option: .init(id: "a", label: "A", effect: "allow"))
  #expect(
    DecisionDetailView.notes(on: choice) == ["Easy to undo, Small effort", "+ Fast", "− Rough"])
}

@MainActor @Test func theRecommendedAnswerSaysWhatItDoesThenWhy() {
  let choice = NessaDecision.Choice(
    id: "a", label: "A", consequence: "Keeps it.", undo: nil, effort: nil, pros: [], cons: [],
    option: .init(id: "a", label: "A", effect: "allow"))
  #expect(DecisionDetailView.rationale(of: choice, reason: "It works.") == "Keeps it.\nIt works.")
  #expect(DecisionDetailView.rationale(of: choice, reason: nil) == "Keeps it.")
}

@Test func answersAreLetteredInOrder() {
  #expect((0..<4).map(NessaOptionLetter.at) == ["A", "B", "C", "D"])
}

// MARK: - Submit path

/// One question answered on its page sends that permission's chosen option for its chat: the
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
  form.pick(allow.id)
  let sent = form.go()
  let submission = try #require(sent)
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

// MARK: - The answer gone with unpicked

@Test func onlyARecommendationThatGrantsNothingIsGoneWithUnpicked() {
  func value(grants: [String], recommended: Bool) -> TodayQuestionValue {
    TodayQuestionValue(
      id: GatewayItemID(gateway: GatewayID(rawValue: "gw-1")!, raw: "c1"), title: "Which?",
      prompt: "", sourceLabel: "", agent: nil, grants: grants,
      options: [
        TodayQuestionOptionValue(id: "a", title: "A"),
        TodayQuestionOptionValue(id: "b", title: "B", isRecommended: recommended),
      ])
  }
  #expect(value(grants: [], recommended: true).suggestedOptionID == "b")
  #expect(value(grants: [], recommended: false).suggestedOptionID == nil)
  #expect(value(grants: ["Runs commands"], recommended: true).suggestedOptionID == nil)

  func decision(grants: [String]) -> NessaDecision {
    NessaDecision(
      question: "Which?", summary: nil, background: nil, steps: [], recommendedIndex: 0,
      reason: nil, choices: [choice("a")], toolName: "ask", commandOrSpec: nil, grants: grants)
  }
  #expect(decision(grants: []).suggestedChoice?.id == "a")
  #expect(decision(grants: ["Runs commands"]).suggestedChoice == nil)
}

@MainActor @Test func aChatThatAsksAgainWaitsAgain() {
  #expect(!DecisionPager.isAnswered(review: "r1", taken: nil))
  #expect(DecisionPager.isAnswered(review: "r1", taken: "r1"))
  // Its next question isn't read yet, then is.
  #expect(DecisionPager.isAnswered(review: nil, taken: "r1"))
  #expect(!DecisionPager.isAnswered(review: "r2", taken: "r1"))
}
