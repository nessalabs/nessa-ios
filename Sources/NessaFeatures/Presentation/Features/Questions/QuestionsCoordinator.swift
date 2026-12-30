import NessaDesignSystem
import SwiftUI

/// Coordinator bridging a ``NessaPermission`` decision and answer callback to ``QuestionsScreen``.
///
/// Nothing is sent to the gateway until the user explicitly taps `"Send answer"`.
struct QuestionsCoordinator: View {
  private let permission: NessaPermission
  private let source: DecisionSource
  private let fallbackBackground: String?
  private let onBack: (() -> Void)?
  private let onOpenChat: (() -> Void)?
  private let onAnswer: (NessaPermission.Option) async -> DecisionAnswer

  @State private var selectedChoiceID: String?
  @State private var isSending = false
  @State private var errorMessage: String?

  init(
    permission: NessaPermission,
    source: DecisionSource,
    fallbackBackground: String? = nil,
    onBack: (() -> Void)? = nil,
    onOpenChat: (() -> Void)? = nil,
    onAnswer: @escaping (NessaPermission.Option) async -> DecisionAnswer
  ) {
    self.permission = permission
    self.source = source
    self.fallbackBackground = fallbackBackground
    self.onBack = onBack
    self.onOpenChat = onOpenChat
    self.onAnswer = onAnswer
  }

  var body: some View {
    let decision = NessaDecision.from(permission: permission, fallbackBackground: fallbackBackground)
    let values = makeValues(from: decision)

    QuestionsScreen(
      values: values,
      selectedChoiceID: $selectedChoiceID,
      onBack: onBack,
      onOpenChat: onOpenChat,
      onSendAnswer: {
        sendAnswer(decision: decision)
      }
    )
  }

  private func makeValues(from decision: NessaDecision) -> QuestionScreenValues {
    let ageText = source.updatedAtMs.map { RelativeAge.short(sinceMs: $0) }
    let choices: [QuestionChoiceValue] = decision.choices.enumerated().map { index, choice in
      QuestionChoiceValue(
        id: choice.id,
        title: choice.label,
        rationale: choice.consequence,
        isRecommended: decision.recommendedIndex == index
      )
    }

    return QuestionScreenValues(
      chatTitle: source.chatName,
      projectName: source.projectName,
      agentName: source.agentName,
      ageText: ageText,
      question: decision.question,
      summary: decision.summary,
      background: decision.background,
      recommendedReason: decision.reason,
      choices: choices,
      isSending: isSending,
      errorMessage: errorMessage
    )
  }

  private func sendAnswer(decision: NessaDecision) {
    let state = QuestionSubmissionState(selectedChoiceID: selectedChoiceID, isSending: isSending)
    guard state.canSend,
          let selectedChoiceID = state.selectedChoiceID,
          let choice = decision.choices.first(where: { $0.id == selectedChoiceID })
    else {
      return
    }

    isSending = true
    errorMessage = nil

    Task {
      let result = await onAnswer(choice.option)
      isSending = false
      if case .failed(let message) = result {
        errorMessage = message
      }
    }
  }
}
