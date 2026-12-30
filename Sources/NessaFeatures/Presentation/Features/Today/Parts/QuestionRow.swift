import NessaDesignSystem
import SwiftUI

/// A waiting question in Today's list on an opened Duo, where it is read and answered beside it.
struct QuestionRow: View {
  let question: TodayQuestionValue
  let chosen: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      ListCard(
        title: question.title, facts: [question.sourceLabel], updatedAtMs: nil, chosen: chosen
      ) {
        if let agent = question.agent { NessaAgentTile(agent: agent, size: TasksStyle.avatar) }
      }
    }
    .buttonStyle(NessaPressStyle(scale: MessagesStyle.headerPressScale))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel([question.title, question.sourceLabel].joined(separator: ", "))
    .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction(.default, action)
  }
}
