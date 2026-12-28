import NessaDesignSystem
import SwiftUI

/// Bottom sheet over the decision doc where the person compares Nessa's
/// structured `OwnerAskChoice` options (consequence, undo, effort, pros and
/// cons). Tapping a choice only selects it; nothing is sent until Submit, so a
/// stray tap while scrolling can't answer the decision.
///
/// A decision with several questions is a tabbed form: a strip of the questions' short
/// headers on top, each tab its question's choices, an answer moving on to the next
/// unanswered tab, and Submit sending every answer once all are given. One question shows
/// no strip.
struct DecisionOptionsSheet: View {
  /// The submit button's title, the same whatever is selected.
  static let submitTitle = "Submit"

  let decision: NessaDecision
  let projectName: String
  /// Every answer, one option per question in question order.
  let onSubmit: ([NessaPermission.Option]) -> Void
  @State private var form: DecisionFormModel
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(
    decision: NessaDecision, projectName: String,
    onSubmit: @escaping ([NessaPermission.Option]) -> Void
  ) {
    self.decision = decision
    self.projectName = projectName
    self.onSubmit = onSubmit
    _form = State(initialValue: DecisionFormModel(questions: decision.questions))
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: NessaSpacing.md) {
        if form.showsTabs {
          DecisionMetaLine(parts: [projectName])
          MessagesSegmentedControl(
            labels: form.tabLabels,
            selectedIndex: Binding(get: { form.tab }, set: { form.show(tab: $0) }),
            accessibilityLabel: "Questions",
            marked: form.answers.answered,
            oneLineLabels: true)
        }
        if let question = form.current {
          // One question keeps the project line over its prompt, as the sheet always read.
          questionPage(question, at: form.tab, projectLine: !form.showsTabs)
            .id(question.id)
            .transition(.opacity)
        }
      }
      .padding(MessagesStyle.horizontal)
      .padding(.top, NessaSpacing.lg)
      .padding(.bottom, NessaSpacing.md)
    }
    .safeAreaInset(edge: .bottom) { submitBar }
    .sensoryFeedback(.selection, trigger: form.answers)
    .foregroundStyle(MessagesStyle.foreground)
  }

  private func questionPage(
    _ question: NessaDecision.Question, at index: Int, projectLine: Bool
  ) -> some View {
    VStack(alignment: .leading, spacing: NessaSpacing.md) {
      VStack(alignment: .leading, spacing: NessaSpacing.xs) {
        if projectLine { DecisionMetaLine(parts: [projectName]) }
        Text(question.prompt)
          .font(MessagesStyle.title)
          .foregroundStyle(MessagesStyle.foreground)
          .fixedSize(horizontal: false, vertical: true)
      }
      GrantLines(decision.grants)
      VStack(spacing: NessaSpacing.sm) {
        ForEach(Array(question.choices.enumerated()), id: \.element.id) { offset, choice in
          DecisionChoiceCard(
            choice: choice,
            recommended: question.recommendedIndex == offset,
            selected: form.answers.selection(at: index) == choice.id
          ) {
            withAnimation(reduceMotion ? nil : NessaMotion.press) {
              form.select(choice.id, at: index)
            }
          }
        }
      }
    }
  }

  private var submitBar: some View {
    Button {
      if let submission = form.answers.submission { onSubmit(submission) }
    } label: {
      Text(Self.submitTitle)
        .lineLimit(1)
        .frame(maxWidth: .infinity)
    }
    .buttonStyle(.nessaPrimary)
    .disabled(!form.answers.canSubmit)
    .padding(.horizontal, MessagesStyle.horizontal)
    .padding(.top, NessaSpacing.sm)
    .padding(.bottom, NessaSpacing.xs)
    .background(MessagesStyle.background)
  }
}

/// One choice as a selectable card: a radio mark, the label, and its
/// consequence, undo/effort, and pros/cons. The agent's pick carries a
/// "Recommended" tag; the selected card gets a bright outline.
private struct DecisionChoiceCard: View {
  let choice: NessaDecision.Choice
  let recommended: Bool
  let selected: Bool
  let action: () -> Void

  private var declines: Bool { choice.option.effect != "allow" }
  private var shape: RoundedRectangle {
    RoundedRectangle(cornerRadius: NessaRadius.xl, style: .continuous)
  }

  var body: some View {
    Button(action: action) {
      HStack(alignment: .firstTextBaseline, spacing: NessaSpacing.sm) {
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
          .font(MessagesStyle.smallIcon)
          .foregroundStyle(selected ? NessaColor.accentInk : MessagesStyle.secondary)
        VStack(alignment: .leading, spacing: NessaSpacing.xs) {
          HStack(spacing: NessaSpacing.xs) {
            Text(choice.label)
              .font(NessaDocumentStyle.body.weight(.semibold))
              .foregroundStyle(
                declines && !selected ? MessagesStyle.secondary : MessagesStyle.foreground)
            Spacer(minLength: NessaSpacing.xs)
            if recommended {
              Text("Recommended")
                .font(MessagesStyle.caption.weight(.semibold))
                .foregroundStyle(NessaColor.accentInk)
            }
          }
          if let consequence = choice.consequence, !consequence.isEmpty {
            Text(consequence)
              .font(MessagesStyle.caption)
              .foregroundStyle(MessagesStyle.secondary)
              .multilineTextAlignment(.leading)
              .fixedSize(horizontal: false, vertical: true)
          }
          if choice.undo != nil || choice.effort != nil {
            HStack(spacing: NessaSpacing.xs) {
              if let undo = choice.undo { pill(undo.label) }
              if let effort = choice.effort { pill(effort.label) }
            }
            .padding(.top, NessaSpacing.xxs)
          }
          if !choice.pros.isEmpty || !choice.cons.isEmpty {
            VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
              ForEach(Array(choice.pros.enumerated()), id: \.offset) { _, pro in
                Text("+ \(pro)").foregroundStyle(MessagesStyle.foreground)
              }
              ForEach(Array(choice.cons.enumerated()), id: \.offset) { _, con in
                Text("− \(con)").foregroundStyle(MessagesStyle.secondary)
              }
            }
            .font(MessagesStyle.caption)
            .multilineTextAlignment(.leading)
            .padding(.top, NessaSpacing.xxs)
          }
        }
      }
      .padding(NessaSpacing.md)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(declines && !selected ? NessaColor.muted : NessaColor.card, in: shape)
      .overlay(
        shape.strokeBorder(
          selected ? MessagesStyle.foreground : NessaColor.hairline,
          lineWidth: selected ? NessaDocumentStyle.selectedStroke : 1))
      .contentShape(shape)
    }
    .buttonStyle(.nessaPress)
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityHint(recommended ? "Recommended" : "")
  }

  private func pill(_ text: String) -> some View {
    Text(text)
      .font(MessagesStyle.caption)
      .foregroundStyle(MessagesStyle.secondary)
      .padding(.horizontal, NessaSpacing.xs)
      .padding(.vertical, NessaSpacing.xxs)
      .background(NessaColor.muted, in: Capsule())
  }
}
