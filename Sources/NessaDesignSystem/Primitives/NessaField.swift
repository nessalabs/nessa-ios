import SwiftUI

/// Single-line text and search field on `NessaColor.surface` ground with an optional
/// leading icon and clear button. A round one is written in at a screen's foot, as a message is.
public struct NessaField: View {
  @Environment(\.nessaMetrics) private var metrics
  @FocusState private var isFocused: Bool

  @Binding private var text: String
  private let prompt: String
  private let leadingIcon: NessaIconName?
  private let clearAccessibilityLabel: String
  private let isRound: Bool
  private let onSubmit: (() -> Void)?

  public init(
    _ prompt: String,
    text: Binding<String>,
    leadingIcon: NessaIconName? = nil,
    clearAccessibilityLabel: String = "Clear text",
    isRound: Bool = false,
    onSubmit: (() -> Void)? = nil
  ) {
    self.prompt = prompt
    self._text = text
    self.leadingIcon = leadingIcon
    self.clearAccessibilityLabel = clearAccessibilityLabel
    self.isRound = isRound
    self.onSubmit = onSubmit
  }

  public var body: some View {
    HStack(spacing: NessaSpacing.xs) {
      if let leadingIcon {
        NessaIcon(leadingIcon, size: 18)
          .foregroundStyle(NessaColor.quietInk)
      }

      TextField(
        prompt,
        text: $text,
        prompt: Text(prompt).foregroundStyle(NessaColor.quietInk)
      )
      .textFieldStyle(.plain)
      .nessaFont(.text)
      .foregroundStyle(NessaColor.ink)
      .focused($isFocused)
      .onSubmit { onSubmit?() }

      if !text.isEmpty {
        Button {
          text = ""
          isFocused = true
        } label: {
          NessaIcon(.close, size: 12, weight: 1.8)
            .foregroundStyle(NessaColor.quietInk)
            .frame(width: 22, height: 22)
            .background(NessaColor.control, in: Circle())
            .frame(minWidth: metrics.minTapTarget, minHeight: metrics.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.nessaPress)
        .accessibilityLabel(clearAccessibilityLabel)
      }
    }
    .padding(.leading, NessaSpacing.sm)
    .padding(.trailing, text.isEmpty ? NessaSpacing.sm : 0)
    .frame(minHeight: max(metrics.messageBoxMinHeight, metrics.minTapTarget))
    .background(
      NessaColor.surface,
      in: RoundedRectangle(
        cornerRadius: isRound ? NessaRadius.sheet : NessaRadius.control, style: .continuous)
    )
  }
}

// MARK: - Previews

private struct NessaFieldPreview: View {
  @State private var emptyQuery = ""
  @State private var filledQuery = "NessaDesignSystem"
  @State private var plainValue = ""

  var body: some View {
    VStack(spacing: NessaSpacing.md) {
      NessaField("Search chats", text: $emptyQuery, leadingIcon: .search)
      NessaField("Search chats", text: $filledQuery, leadingIcon: .search, clearAccessibilityLabel: "Clear search")
      NessaField("Branch name", text: $plainValue)
    }
    .padding(NessaSpacing.lg)
    .background(NessaColor.ground)
  }
}

#Preview("Field — Dark") {
  NessaFieldPreview()
    .preferredColorScheme(.dark)
}

#Preview("Field — Light") {
  NessaFieldPreview()
    .preferredColorScheme(.light)
}

#Preview("Field — Accessibility XXL") {
  NessaFieldPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}

private struct NessaFieldLongPreview: View {
  @State private var query = "https://github.com/nessalabs/nessa-ios/pull/142/files#diff-primitives"

  var body: some View {
    NessaField("Address", text: $query, leadingIcon: .site)
      .padding(NessaSpacing.lg)
      .background(NessaColor.ground)
  }
}

#Preview("Field — Long Text") {
  NessaFieldLongPreview()
    .preferredColorScheme(.dark)
}
