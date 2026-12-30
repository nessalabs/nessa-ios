import NessaDesignSystem
import SwiftUI

extension View {
  /// The large card for something that waits on the person.
  func askCard() -> some View {
    padding(StepsStyle.cardInset)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        StepsStyle.cardFill,
        in: RoundedRectangle(cornerRadius: StepsStyle.cardRadius, style: .continuous))
  }
}

/// What a card asks, and one quiet line under it.
struct AskTitle: View {
  let title: String
  var detail: String? = nil

  var body: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
      Text(title).font(StepsStyle.cardTitle).foregroundStyle(WorkStyle.ink)
        .accessibilityAddTraits(.isHeader)
      if let detail, !detail.isEmpty {
        Text(detail).font(StepsStyle.line).foregroundStyle(WorkStyle.quietInk)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
  }
}

/// One answer to choose. Choosing sends nothing.
struct AskChoice: View {
  /// The letter an ``AnswerBar`` under the choices picks it by.
  var letter: String? = nil
  let title: String
  var isRecommended = false
  let detail: String?
  let chosen: Bool
  let choose: () -> Void

  var body: some View {
    Button(action: choose) {
      HStack(alignment: letter == nil ? .center : .top, spacing: StepsStyle.stepGap) {
        if let letter { NessaLetterTile(letter) }
        VStack(alignment: .leading, spacing: MessagesStyle.rowLineGap) {
          Text(title).font(StepsStyle.choice).foregroundStyle(WorkStyle.ink)
          if isRecommended { NessaCountLabel("Recommended", style: .pill) }
          if let detail, !detail.isEmpty {
            Text(detail).font(StepsStyle.choiceDetail).foregroundStyle(WorkStyle.quietInk)
          }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        NessaIcon(.check, size: WorkStyle.rowIcon).foregroundStyle(WorkStyle.ink)
          .opacity(chosen ? 1 : 0)
      }
      .padding(.horizontal, StepsStyle.exactHorizontal)
      .padding(.vertical, StepsStyle.choicePadding)
      .frame(minHeight: detail == nil ? StepsStyle.rowHeight : StepsStyle.choiceHeight)
      .background(
        chosen ? StepsStyle.chosenFill : StepsStyle.choiceFill,
        in: RoundedRectangle(cornerRadius: StepsStyle.choiceRadius, style: .continuous)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(NessaPressStyle(scale: MessagesStyle.headerPressScale))
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }
}

/// A field for the person's own words on a card.
struct AskField: View {
  let prompt: String
  @Binding var text: String
  var startsFocused = false
  @FocusState private var focused: Bool

  var body: some View {
    TextField(
      "", text: $text, prompt: Text(prompt).foregroundStyle(WorkStyle.quietInk), axis: .vertical
    )
    .font(StepsStyle.step)
    .foregroundStyle(WorkStyle.ink)
    .lineLimit(StepsStyle.fieldLines)
    .focused($focused)
    .padding(.horizontal, StepsStyle.exactHorizontal)
    .padding(.vertical, StepsStyle.choicePadding)
    .frame(minHeight: StepsStyle.fieldHeight)
    .background(
      StepsStyle.exactFill,
      in: RoundedRectangle(cornerRadius: StepsStyle.fieldRadius, style: .continuous)
    )
    .contentShape(Rectangle())
    // A tap in the chat puts the keyboard away, a tap here too: this one takes it back after.
    .simultaneousGesture(TapGesture().onEnded { Task { focused = true } })
    .accessibilityLabel(prompt)
    .onAppear { if startsFocused { focused = true } }
  }
}

/// A quiet way on under a card's large buttons.
struct AskQuietButton: View {
  let title: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Text(title).font(StepsStyle.line).foregroundStyle(WorkStyle.quietInk)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, minHeight: StepsStyle.lineHeight)
        .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
  }
}
