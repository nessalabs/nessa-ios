import NessaDesignSystem
import SwiftUI

/// Something the agent needs to know, answered in place: an option, the person's own words, or
/// both where the agent takes both. Several questions come one after another and go together.
struct QuestionCard: View {
  let question: NessaQuestion
  let onAnswer: ([NessaQuestionChoice]) async -> DecisionAnswer
  @State private var answer: QuestionAnswer
  @State private var place = 0
  @State private var sending = false
  @State private var failure: String?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(
    question: NessaQuestion, onAnswer: @escaping ([NessaQuestionChoice]) async -> DecisionAnswer
  ) {
    self.question = question
    self.onAnswer = onAnswer
    _answer = State(initialValue: QuestionAnswer(question))
  }

  var body: some View {
    let asks = question.asks
    if let ask = asks.indices.contains(place) ? asks[place] : nil {
      let last = place == asks.count - 1
      VStack(alignment: .leading, spacing: StepsStyle.stepGap) {
        if asks.count > 1 {
          Text("\(place + 1) of \(asks.count)").font(WorkStyle.rowDetail)
            .foregroundStyle(WorkStyle.quietInk)
        }
        AskTitle(title: ask.prompt, detail: place == 0 ? question.message : nil)
        ForEach(ask.options) { option in
          AskChoice(
            title: option.label, detail: option.description,
            chosen: answer.isChosen(option.value, of: ask)
          ) { answer.toggle(option.value, of: ask) }
        }
        if ask.freeText {
          AskField(
            prompt: ask.options.isEmpty ? "Your answer" : "Or answer in your own words",
            text: Binding(
              get: { answer.ownWords(for: ask) }, set: { answer.say($0, for: ask) }))
        }
        Button(last ? (sending ? "Sending…" : "Send answer") : "Next") {
          if last { send() } else { move(1) }
        }
        .buttonStyle(WorkButtonStyle(primary: true))
        .disabled(last ? !answer.canSend : !answer.allows(ask))
        if place > 0 { AskQuietButton(title: "Back") { move(-1) } }
      }
      .disabled(sending)
      .askCard()
      .sensoryFeedback(.selection, trigger: answer.choices.map(\.values))
      .answerFailureAlert($failure)
    }
  }

  private func move(_ step: Int) {
    NessaKeyboard.dismiss()
    withAnimation(reduceMotion ? nil : NessaMotion.morph) { place += step }
  }
  private func send() {
    guard !sending else { return }
    NessaKeyboard.dismiss()
    sending = true
    Task {
      let result = await onAnswer(answer.choices)
      sending = false
      if case .failed(let words) = result { failure = words }
    }
  }
}

/// What an agent may do once an ask is approved, wherever that ask can be answered.
struct GrantLines: View {
  let grants: [String]
  init(_ grants: [String]) { self.grants = grants }

  var body: some View {
    if !grants.isEmpty {
      VStack(alignment: .leading, spacing: StepsStyle.titleGap) {
        ForEach(grants, id: \.self) { Text($0) }
      }
      .font(StepsStyle.step).foregroundStyle(WorkStyle.ink)
      .fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// A decision with choices of its own, answered in place. What the agent wrote around it opens
/// on its own page.
struct DecisionCard: View {
  let permission: NessaPermission
  var source: AskSource?
  let onRead: (() -> Void)?
  let onAnswer: (NessaPermission.Option) async -> DecisionAnswer
  private let decision: NessaDecision
  @State private var chosen: String?
  @State private var sending = false
  @State private var failure: String?

  init(
    permission: NessaPermission, source: AskSource? = nil, onRead: (() -> Void)?,
    onAnswer: @escaping (NessaPermission.Option) async -> DecisionAnswer
  ) {
    self.permission = permission
    self.source = source
    self.onRead = onRead
    self.onAnswer = onAnswer
    let decision = NessaDecision.from(permission: permission, fallbackBackground: nil)
    self.decision = decision
    _chosen = State(initialValue: decision.grants.isEmpty ? decision.recommendedChoice?.id : nil)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: StepsStyle.stepGap) {
      if let source { source }
      AskTitle(title: decision.question, detail: decision.summary ?? (decision.grants.isEmpty ? nil : decision.reason))
      GrantLines(decision.grants)
      ForEach(decision.choices) { choice in
        AskChoice(title: choice.label, detail: choice.consequence, chosen: chosen == choice.id) {
          chosen = choice.id
        }
      }
      Button(sending ? "Sending…" : "Send answer", action: send)
        .buttonStyle(WorkButtonStyle(primary: true))
        .disabled(chosen == nil)
      if let onRead,
        decision.background != nil || (decision.reason != nil && decision.grants.isEmpty)
          || !decision.steps.isEmpty
      {
        AskQuietButton(title: "Read more", action: onRead)
      }
    }
    .disabled(sending)
    .askCard()
    .sensoryFeedback(.selection, trigger: chosen)
    .answerFailureAlert($failure)
  }

  private func send() {
    guard !sending, let option = decision.choices.first(where: { $0.id == chosen })?.option else {
      return
    }
    sending = true
    Task {
      let result = await onAnswer(option)
      sending = false
      if case .failed(let words) = result { failure = words }
    }
  }
}
