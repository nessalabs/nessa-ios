import NessaDesignSystem
import SwiftUI

/// Stacked deck of waiting agent questions on Today.
///
/// The front card is ready to answer immediately; answering slides the next question up, and
/// one can wait while the next is looked at.
/// Renders nothing when `questions` is empty.
struct QuestionDeck: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  let questions: [TodayQuestionValue]
  let onOpenQuestion: (TodayQuestionValue) -> Void
  let onAnswer: (TodayQuestionValue, String) async -> DecisionAnswer
  /// An answer was taken and the next question is in front.
  let onMoveOn: () -> Void

  /// The deck's first line, for the page to scroll back to.
  enum Place: Hashable { case top }

  /// What the person picked on a question; its recommended answer until then.
  @State private var pick: (question: String, option: String)?
  /// The question in front once the person moved on; the first one otherwise.
  @State private var chosenKey: String?
  /// The one that takes over from the question being answered, which can leave the list before
  /// its answer is known to be taken.
  @State private var followingKey: String?
  /// The question whose answer is on its way.
  @State private var busyKey: String?

  private var place: Int {
    questions.firstIndex { $0.key == chosenKey } ?? questions.firstIndex { $0.key == followingKey }
      ?? 0
  }

  var body: some View {
    if !questions.isEmpty {
      let place = place
      let current = questions[place]
      VStack(alignment: .leading, spacing: NessaSpacing.xs) {
        HStack(spacing: NessaSpacing.xs) {
          NessaGroupTitle("Needs you", count: questions.count)
          Spacer(minLength: 0)
          if questions.count > 1 {
            NessaCountLabel("\(place + 1) of \(questions.count)", style: .pill)
            NessaIconButton(
              .chevronRight, variant: .quiet, accessibilityLabel: "Next question"
            ) {
              chosenKey = questions[(place + 1) % questions.count].key
            }
            .disabled(busyKey == current.key)
          }
        }
        .id(Place.top)

        ZStack(alignment: .bottom) {
          if questions.count > 1 {
            NessaCard(cornerRadius: metrics.questionCardRadius, padding: NessaSpacing.md) {
              Color.clear.frame(height: NessaSpacing.md)
            }
            .scaleEffect(x: NessaCardBehindStyle.scale, y: 1, anchor: .bottom)
            .offset(y: NessaSpacing.xs)
            .opacity(NessaCardBehindStyle.opacity)
            .accessibilityHidden(true)
          }

          frontCard(current)
            .id(current.key)
            .transition(NessaMotion.stepOn)
        }
        .padding(.bottom, questions.count > 1 ? NessaSpacing.xs : 0)
      }
      .animation(reduceMotion ? nil : NessaMotion.step, value: current.key)
      // One being answered stays in front when another arrives.
      .onChange(of: busyKey == current.key || pick?.question == current.key) { _, answering in
        if answering { chosenKey = current.key }
      }
    }
  }

  private func frontCard(_ question: TodayQuestionValue) -> some View {
    let picked = pick?.question == question.key ? pick?.option : question.suggestedOptionID
    let isBusy = Binding(
      get: { busyKey == question.key },
      set: { busy in
        if busy { busyKey = question.key } else if busyKey == question.key { busyKey = nil }
      })
    func choose(_ option: String?) { pick = option.map { (question.key, $0) } }
    return NessaCard(cornerRadius: metrics.questionCardRadius, padding: NessaSpacing.cardPadding) {
      VStack(alignment: .leading, spacing: NessaSpacing.sm) {
        HStack(alignment: .center, spacing: NessaSpacing.sm) {
          NessaAgentAvatar(agent: question.agent, badge: .asks)

          VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
            Text(question.title)
              .nessaFont(.textSemibold)
              .foregroundStyle(NessaColor.ink)
              // The question itself is never cut short.
              .fixedSize(horizontal: false, vertical: true)
            Text(question.sourceLabel)
              .nessaFont(.age)
              .foregroundStyle(NessaColor.quietInk)
              .lineLimit(1)
          }

          Spacer(minLength: NessaSpacing.xs)

          if question.review != nil {
            NessaIconButton(
              .details,
              variant: .filled,
              accessibilityLabel: "Open full question"
            ) {
              onOpenQuestion(question)
            }
          }
        }

        if !question.prompt.isEmpty {
          Text(question.prompt)
            .nessaFont(.question)
            .foregroundStyle(NessaColor.ink)
            .fixedSize(horizontal: false, vertical: true)
        }

        if let request = question.request { RequestContents(request: request) }
        GrantLines(question.grants)

        if !question.options.isEmpty {
          NessaOptionList(
            options: question.options.map { option in
              NessaOptionList<String>.Option(
                id: option.id,
                title: option.title,
                rationale: option.rationale,
                isRecommended: option.isRecommended
              )
            },
            isLettered: true,
            selection: Binding(get: { picked }, set: { choose($0) })
          )
          .disabled(isBusy.wrappedValue)

          AnswerBar(
            answers: question.options.map { .init(id: $0.id, title: $0.title) },
            picked: picked, place: .card, isBusy: isBusy, onPick: { choose($0) }
          ) { answer in
            await send(answer, to: question)
          }
        } else {
          NessaMainButton(
            question.review == nil ? "Answer in the chat" : "Open question", variant: .quiet
          ) {
            onOpenQuestion(question)
          }
        }
      }
    }
  }

  private func send(_ answer: String, to question: TodayQuestionValue) async -> DecisionAnswer {
    let next = DecisionPager.next(after: question.key, in: questions.map(\.key))
    followingKey = next
    let result = await onAnswer(question, answer)
    followingKey = nil
    if result == .taken {
      chosenKey = next
      onMoveOn()
    }
    return result
  }
}
