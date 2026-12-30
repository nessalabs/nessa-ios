import NessaDesignSystem
import SwiftUI

/// Bottom sheet over the decision's page with its answers. Tapping one only chooses it; nothing
/// is sent until Submit, so a stray tap while scrolling can't answer the decision.
///
/// A decision with several questions is a tabbed form: a strip of the questions' short
/// headers on top, each tab its question's choices, an answer moving on to the next
/// unanswered tab, and Submit sending every answer once all are given. One question shows
/// no strip.
struct DecisionOptionsSheet: View {
  /// The submit button's title, the same whatever is selected.
  static let submitTitle = "Submit"

  let decision: NessaDecision
  /// Every answer, one option per question in question order.
  let onSubmit: ([NessaPermission.Option]) -> Void
  @State private var form: DecisionFormModel

  init(
    decision: NessaDecision,
    onSubmit: @escaping ([NessaPermission.Option]) -> Void
  ) {
    self.decision = decision
    self.onSubmit = onSubmit
    _form = State(initialValue: DecisionFormModel(questions: decision.questions))
  }

  var body: some View {
    NessaFittedSheet {
      VStack(alignment: .leading, spacing: NessaSpacing.lg) {
        if form.showsTabs {
          MessagesSegmentedControl(
            labels: form.tabLabels,
            selectedIndex: Binding(get: { form.tab }, set: { form.show(tab: $0) }),
            accessibilityLabel: "Questions",
            marked: form.answers.answered,
            oneLineLabels: true)
        }
        if let question = form.current {
          questionPage(question, at: form.tab)
            .id(question.id)
            .transition(.opacity)
        }
      }
    } foot: {
      submitButton
    }
    .sensoryFeedback(.selection, trigger: form.answers)
  }

  private func questionPage(_ question: NessaDecision.Question, at index: Int) -> some View {
    VStack(alignment: .leading, spacing: NessaSpacing.lg) {
      Text(question.prompt)
        .nessaFont(.pageTitle)
        .foregroundStyle(NessaColor.ink)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
      GrantLines(decision.grants)
      NessaOptionList(
        options: question.choices.enumerated().map { offset, choice in
          NessaOptionList<String>.Option(
            id: choice.id, title: choice.label, rationale: choice.consequence,
            isRecommended: question.recommendedIndex == offset, notes: Self.notes(on: choice))
        },
        on: .page,
        selection: Binding(
          get: { form.answers.selection(at: index) },
          set: { id in if let id { form.select(id, at: index) } }))
    }
  }

  /// How hard a choice is to take back and to do, then what speaks for and against it.
  static func notes(on choice: NessaDecision.Choice) -> [String] {
    let cost = [choice.undo?.label, choice.effort?.label].compactMap(\.self)
    return (cost.isEmpty ? [] : [cost.joined(separator: ", ")])
      + choice.pros.map { "+ \($0)" } + choice.cons.map { "− \($0)" }
  }

  private var submitButton: some View {
    Button {
      if let submission = form.answers.submission { onSubmit(submission) }
    } label: {
      Text(Self.submitTitle)
        .lineLimit(1)
        .frame(maxWidth: .infinity)
    }
    .buttonStyle(.nessaPrimary)
    .disabled(!form.answers.canSubmit)
  }
}
