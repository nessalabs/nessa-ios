import NessaDesignSystem
import SwiftUI

/// Bottom sheet over the decision doc where the person compares Nessa's
/// structured `OwnerAskChoice` options (consequence, undo, effort, pros and
/// cons). Tapping a choice only selects it; nothing is sent until Submit, so a
/// stray tap while scrolling can't answer the decision.
struct DecisionOptionsSheet: View {
  let decision: NessaDecision
  let projectName: String
  let onAnswer: (NessaPermission.Option) -> Void
  @State private var selection: NessaDecision.Choice.ID?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var selected: NessaDecision.Choice? {
    decision.choices.first { $0.id == selection }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: NessaSpacing.md) {
        VStack(alignment: .leading, spacing: NessaSpacing.xs) {
          DecisionMetaLine(parts: [projectName])
          Text(decision.question)
            .font(MessagesStyle.title)
            .foregroundStyle(MessagesStyle.foreground)
            .fixedSize(horizontal: false, vertical: true)
        }
        VStack(spacing: NessaSpacing.sm) {
          ForEach(Array(decision.choices.enumerated()), id: \.element.id) { index, choice in
            DecisionChoiceCard(
              choice: choice,
              recommended: decision.recommendedIndex == index,
              selected: selection == choice.id
            ) {
              withAnimation(reduceMotion ? nil : NessaMotion.press) { selection = choice.id }
            }
          }
        }
      }
      .padding(MessagesStyle.horizontal)
      .padding(.top, NessaSpacing.lg)
      .padding(.bottom, NessaSpacing.md)
    }
    .safeAreaInset(edge: .bottom) { submitBar }
    .sensoryFeedback(.selection, trigger: selection)
    .foregroundStyle(MessagesStyle.foreground)
  }

  private var submitBar: some View {
    Button {
      if let selected { onAnswer(selected.option) }
    } label: {
      Text(selected.map { "Submit · \($0.label)" } ?? "Choose an option")
        .lineLimit(1)
        .frame(maxWidth: .infinity)
    }
    .buttonStyle(.nessaPrimary)
    .disabled(selected == nil)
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
