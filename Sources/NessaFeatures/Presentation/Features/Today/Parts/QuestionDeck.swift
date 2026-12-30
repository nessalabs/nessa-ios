import NessaDesignSystem
import SwiftUI

/// Stacked deck of waiting agent questions on Today.
///
/// The front card is ready to answer immediately; answering slides the next question up.
/// Renders nothing when `questions` is empty.
struct QuestionDeck: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  let questions: [TodayQuestionValue]
  let onOpenQuestion: (GatewayItemID) -> Void
  let onAnswer: (GatewayItemID, String) -> Void

  @State private var selectedOptionID: String?

  var body: some View {
    if let current = questions.first {
      VStack(alignment: .leading, spacing: NessaSpacing.xs) {
        HStack(spacing: NessaSpacing.xs) {
          NessaGroupTitle("Needs you", count: questions.count)
          Spacer(minLength: 0)
          if questions.count > 1 {
            NessaCountLabel("1 of \(questions.count)", style: .pill)
          }
        }

        ZStack(alignment: .bottom) {
          if questions.count > 1 {
            NessaCard(cornerRadius: metrics.questionCardRadius, padding: NessaSpacing.md) {
              Color.clear.frame(height: NessaSpacing.md)
            }
            .scaleEffect(x: 0.96, y: 1, anchor: .bottom)
            .offset(y: NessaSpacing.xs)
            .opacity(0.6)
            .accessibilityHidden(true)
          }

          frontCard(current)
            .id(current.id)
            .transition(
              .asymmetric(
                insertion: .move(edge: .bottom).combined(with: .opacity),
                removal: .move(edge: .top).combined(with: .opacity)
              )
            )
        }
        .padding(.bottom, questions.count > 1 ? NessaSpacing.xs : 0)
      }
      .animation(reduceMotion ? nil : NessaMotion.morph, value: current.id)
      .onChange(of: current.id) { _, _ in
        selectedOptionID = nil
      }
    }
  }

  private func frontCard(_ question: TodayQuestionValue) -> some View {
    NessaCard(cornerRadius: metrics.questionCardRadius, padding: NessaSpacing.cardPadding) {
      VStack(alignment: .leading, spacing: NessaSpacing.sm) {
        HStack(alignment: .center, spacing: NessaSpacing.sm) {
          NessaAgentAvatar(agent: question.agent, badge: .asks)

          VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
            Text(question.title)
              .nessaFont(.textSemibold)
              .foregroundStyle(NessaColor.ink)
              .lineLimit(2)
            Text(question.sourceLabel)
              .nessaFont(.age)
              .foregroundStyle(NessaColor.quietInk)
              .lineLimit(1)
          }

          Spacer(minLength: NessaSpacing.xs)

          NessaIconButton(
            .file,
            variant: .filled,
            accessibilityLabel: "Open full question"
          ) {
            onOpenQuestion(question.id)
          }
        }

        if !question.prompt.isEmpty {
          Text(question.prompt)
            .nessaFont(.question)
            .foregroundStyle(NessaColor.ink)
            .fixedSize(horizontal: false, vertical: true)
        }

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
            selection: $selectedOptionID
          )

          NessaMainButton("Send answer", variant: .primary) {
            guard let selectedOptionID else { return }
            withAnimation(reduceMotion ? nil : NessaMotion.morph) {
              onAnswer(question.id, selectedOptionID)
              self.selectedOptionID = nil
            }
          }
          .disabled(selectedOptionID == nil)
        } else {
          NessaMainButton("Open question", variant: .quiet) {
            onOpenQuestion(question.id)
          }
        }
      }
    }
  }
}
