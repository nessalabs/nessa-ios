import SwiftUI

/// Unified message input box shared by chats, terminals (single-line), and new chats.
///
/// Renders on `NessaColor.surface` at `nessaMetrics.messageBoxMinHeight`, with optional
/// leading attachment action and trailing voice, send (`NessaColor.accent`), or stop action.
public struct NessaMessageBox: View {
  public enum Mode: Sendable, Equatable, Hashable {
    case singleLine
    case multiLine
  }

  @Environment(\.nessaMetrics) private var metrics

  private let placeholder: String
  @Binding private var text: String
  private let mode: Mode
  private let isSending: Bool
  private let isSendDisabled: Bool
  private let onAttach: (() -> Void)?
  private let onVoice: (() -> Void)?
  private let onStop: (() -> Void)?
  private let onSend: () -> Void

  public init(
    placeholder: String = "Message",
    text: Binding<String>,
    mode: Mode = .multiLine,
    isSending: Bool = false,
    isSendDisabled: Bool = false,
    onAttach: (() -> Void)? = nil,
    onVoice: (() -> Void)? = nil,
    onStop: (() -> Void)? = nil,
    onSend: @escaping () -> Void
  ) {
    self.placeholder = placeholder
    self._text = text
    self.mode = mode
    self.isSending = isSending
    self.isSendDisabled = isSendDisabled
    self.onAttach = onAttach
    self.onVoice = onVoice
    self.onStop = onStop
    self.onSend = onSend
  }

  public var body: some View {
    let minHeight = max(metrics.messageBoxMinHeight, metrics.minTapTarget)
    let actionDiameter = max(min(metrics.messageBoxMinHeight - 10, 34), 30)
    let shape = RoundedRectangle(
      cornerRadius: mode == .singleLine ? NessaRadius.pill : NessaRadius.card,
      style: .continuous
    )

    HStack(alignment: .bottom, spacing: NessaSpacing.xxs) {
      if let onAttach {
        NessaIconButton(
          .plus,
          variant: .quiet,
          accessibilityLabel: "Add attachment",
          size: actionDiameter,
          action: onAttach
        )
      }

      inputField
        .padding(.leading, onAttach == nil ? NessaSpacing.sm : 0)
        .padding(.vertical, NessaSpacing.xs)
        .frame(minHeight: minHeight, alignment: .center)

      trailingButton(diameter: actionDiameter)
    }
    .padding(.horizontal, NessaSpacing.xxs)
    .frame(minHeight: minHeight)
    .background(NessaColor.surface, in: shape)
  }

  @ViewBuilder
  private var inputField: some View {
    switch mode {
    case .singleLine:
      TextField(
        placeholder,
        text: $text,
        prompt: Text(placeholder).foregroundStyle(NessaColor.quietInk)
      )
      .textFieldStyle(.plain)
      .nessaFont(.text)
      .foregroundStyle(NessaColor.ink)
      .onSubmit {
        if canSend {
          onSend()
        }
      }

    case .multiLine:
      TextField(
        placeholder,
        text: $text,
        prompt: Text(placeholder).foregroundStyle(NessaColor.quietInk),
        axis: .vertical
      )
      .textFieldStyle(.plain)
      .nessaFont(.text)
      .foregroundStyle(NessaColor.ink)
      .lineLimit(1...6)
    }
  }

  @ViewBuilder
  private func trailingButton(diameter: CGFloat) -> some View {
    if isSending, let onStop {
      NessaIconButton(
        .stop,
        variant: .filled,
        accessibilityLabel: "Stop",
        size: diameter,
        action: onStop
      )
    } else if hasText || onVoice == nil {
      Button(action: onSend) {
        NessaIcon(.send, size: max((diameter * 0.5).rounded(), 14), weight: 1.7)
          .foregroundStyle(canSend ? Color.white : NessaColor.quietInk)
          .frame(width: diameter, height: diameter)
          .background(canSend ? NessaColor.accent : NessaColor.control, in: Circle())
          .frame(minWidth: metrics.minTapTarget, minHeight: metrics.minTapTarget)
          .contentShape(Circle())
      }
      .buttonStyle(.nessaPress)
      .disabled(!canSend)
      .accessibilityLabel("Send message")
    } else if let onVoice {
      NessaIconButton(
        .wave,
        variant: .quiet,
        accessibilityLabel: "Voice input",
        size: diameter,
        action: onVoice
      )
    }
  }

  private var hasText: Bool {
    !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private var canSend: Bool {
    hasText && !isSendDisabled && !isSending
  }
}

// MARK: - Previews

private struct NessaMessageBoxPreview: View {
  @State private var emptyDraft = ""
  @State private var filledDraft = "Run the verification suite and check dark and light previews."
  @State private var terminalCommand = "swift test"

  var body: some View {
    VStack(spacing: NessaSpacing.md) {
      NessaMessageBox(
        placeholder: "Message",
        text: $emptyDraft,
        onAttach: {},
        onVoice: {},
        onSend: {}
      )

      NessaMessageBox(
        placeholder: "Message",
        text: $filledDraft,
        onAttach: {},
        onVoice: {},
        onSend: {}
      )

      NessaMessageBox(
        placeholder: "Run command",
        text: $terminalCommand,
        mode: .singleLine,
        onSend: {}
      )

      NessaMessageBox(
        placeholder: "Working…",
        text: $emptyDraft,
        isSending: true,
        onStop: {},
        onSend: {}
      )
    }
    .padding(NessaSpacing.md)
    .background(NessaColor.ground)
  }
}

#Preview("MessageBox — Dark") {
  NessaMessageBoxPreview()
    .preferredColorScheme(.dark)
}

#Preview("MessageBox — Light") {
  NessaMessageBoxPreview()
    .preferredColorScheme(.light)
}

#Preview("MessageBox — Duo") {
  NessaMessageBoxPreview()
    .environment(\.nessaMetrics, .duo)
    .preferredColorScheme(.dark)
}

#Preview("MessageBox — Accessibility XXL") {
  NessaMessageBoxPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}
