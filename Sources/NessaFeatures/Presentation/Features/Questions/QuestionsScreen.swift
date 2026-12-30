import NessaDesignSystem
import SwiftUI

/// Pure presentational full-question screen showing what the agent asks, selectable
/// answers via ``NessaOptionList``, recommendation rationale, and an explicit
/// `"Send answer"` primary button.
public struct QuestionsScreen: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.nessaScreenPlacement) private var placement

  private let values: QuestionScreenValues
  @Binding private var selectedChoiceID: String?
  private let onBack: (() -> Void)?
  private let onOpenChat: (() -> Void)?
  private let onSendAnswer: () -> Void

  public init(
    values: QuestionScreenValues,
    selectedChoiceID: Binding<String?>,
    onBack: (() -> Void)? = nil,
    onOpenChat: (() -> Void)? = nil,
    onSendAnswer: @escaping () -> Void
  ) {
    self.values = values
    self._selectedChoiceID = selectedChoiceID
    self.onBack = onBack
    self.onOpenChat = onOpenChat
    self.onSendAnswer = onSendAnswer
  }

  public var body: some View {
    let submission = QuestionSubmissionState(
      selectedChoiceID: selectedChoiceID,
      isSending: values.isSending
    )

    NessaScreenFrame(values.chatTitle, detail: values.metaLine, back: onBack) {
      if let onOpenChat {
        NessaIconButton(.chats, variant: .quiet, accessibilityLabel: "Open chat", action: onOpenChat)
      }
    } content: {
      ScrollView {
        VStack(alignment: .leading, spacing: NessaSpacing.md) {
          questionHeader

          if let reason = values.recommendedReason, !reason.isEmpty {
            NessaCard {
              VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
                NessaGroupTitle("Why recommended")
                Text(reason)
                  .nessaFont(.secondLine)
                  .foregroundStyle(NessaColor.ink)
              }
            }
          }

          NessaOptionList(
            options: values.choices.map { choice in
              NessaOptionList<String>.Option(
                id: choice.id,
                title: choice.title,
                rationale: choice.rationale,
                isRecommended: choice.isRecommended
              )
            },
            selection: $selectedChoiceID
          )

          if let background = values.background, !background.isEmpty {
            NessaCard {
              VStack(alignment: .leading, spacing: NessaSpacing.xs) {
                NessaGroupTitle("Context")
                Text(background)
                  .nessaFont(.secondLine)
                  .foregroundStyle(NessaColor.ink)
                  .textSelection(.enabled)
              }
            }
          }

          if let errorMessage = values.errorMessage, !errorMessage.isEmpty {
            Text(errorMessage)
              .nessaFont(.secondLine)
              .foregroundStyle(NessaColor.removed)
          }
        }
        .padding(.horizontal, horizontalMargin)
        .padding(.vertical, NessaSpacing.md)
      }
    } foot: {
      NessaMainButton(
        values.isSending ? "Sending…" : "Send answer",
        variant: .primary,
        action: onSendAnswer
      )
      .disabled(!submission.canSend)
      .padding(.horizontal, horizontalMargin)
      .padding(.vertical, NessaSpacing.sm)
    }
  }

  private var horizontalMargin: CGFloat {
    placement == .detail ? metrics.detailMargin : metrics.pageMargin
  }

  private var questionHeader: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      Text(values.question)
        .nessaFont(.question)
        .foregroundStyle(NessaColor.ink)

      if let summary = values.summary, !summary.isEmpty {
        Text(summary)
          .nessaFont(.secondLine)
          .foregroundStyle(NessaColor.quietInk)
      }
    }
  }
}

// MARK: - Previews

private struct QuestionsScreenPreview: View {
  @State private var selected: String? = "keep"

  private let sampleValues = QuestionScreenValues(
    chatTitle: "Refactor navigation",
    projectName: "nessa-ios",
    agentName: "Claude",
    ageText: "4m ago",
    question: "Should I keep the legacy screens compiled alongside the new feature folders?",
    summary: "Keeping them lets each step land incrementally without breaking existing routes.",
    background: "The design brief specifies one pull request per step, removing old screens in Step 10.",
    recommendedReason: "Minimizes merge conflicts while other tabs are still migrating.",
    choices: [
      .init(
        id: "keep",
        title: "Keep legacy screens until Step 10",
        rationale: "App stays runnable after every step.",
        isRecommended: true
      ),
      .init(
        id: "delete",
        title: "Delete legacy screens immediately",
        rationale: "Requires updating every route in the same commit."
      ),
    ]
  )

  var body: some View {
    QuestionsScreen(
      values: sampleValues,
      selectedChoiceID: $selected,
      onBack: {},
      onOpenChat: {},
      onSendAnswer: {}
    )
  }
}

#Preview("Questions — Dark") {
  QuestionsScreenPreview()
    .preferredColorScheme(.dark)
}

#Preview("Questions — Light") {
  QuestionsScreenPreview()
    .preferredColorScheme(.light)
}
