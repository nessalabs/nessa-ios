import NessaDesignSystem
import SwiftUI

/// Pure presentational screen for one active or finished terminal session.
///
/// Uses ``NessaMessageBox`` in `.singleLine` mode for command entry.
public struct TerminalSessionScreen: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.nessaScreenPlacement) private var placement

  private let values: TerminalSessionValues
  @Binding private var commandDraft: String
  private let onBack: (() -> Void)?
  private let onRunCommand: () -> Void
  private let onInterrupt: (() -> Void)?
  private let onCloseTerminal: (() -> Void)?

  public init(
    values: TerminalSessionValues,
    commandDraft: Binding<String>,
    onBack: (() -> Void)? = nil,
    onRunCommand: @escaping () -> Void = {},
    onInterrupt: (() -> Void)? = nil,
    onCloseTerminal: (() -> Void)? = nil
  ) {
    self.values = values
    self._commandDraft = commandDraft
    self.onBack = onBack
    self.onRunCommand = onRunCommand
    self.onInterrupt = onInterrupt
    self.onCloseTerminal = onCloseTerminal
  }

  public var body: some View {
    NessaScreenFrame(values.title, detail: values.statusText, back: onBack) {
      if values.isRunning, let onInterrupt {
        NessaIconButton(.stop, variant: .quiet, accessibilityLabel: "Stop running command", action: onInterrupt)
      }
      if let onCloseTerminal {
        NessaIconButton(.close, variant: .quiet, accessibilityLabel: "Close terminal", action: onCloseTerminal)
      }
    } content: {
      if values.outputLines.isEmpty {
        NessaEmptyPlace(
          icon: .terminal,
          title: values.isRunning ? "Ready for commands" : "No output recorded",
          subtitle: values.isRunning ? "Type a command below to run it on your workstation." : values.statusText
        )
      } else {
        ScrollView {
          ScrollView(.horizontal, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: NessaSpacing.xxs) {
              ForEach(Array(values.outputLines.enumerated()), id: \.offset) { _, line in
                Text(line.isEmpty ? " " : line)
                  .font(NessaType.mono)
                  .foregroundStyle(NessaColor.ink)
                  .textSelection(.enabled)
              }
            }
            .padding(NessaSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
          }
          .background(
            NessaColor.surface,
            in: RoundedRectangle(cornerRadius: metrics.cardRadius, style: .continuous)
          )
          .padding(.horizontal, horizontalMargin)
          .padding(.vertical, NessaSpacing.sm)
        }
      }
    } foot: {
      VStack(alignment: .leading, spacing: NessaSpacing.xs) {
        if let failure = values.failureMessage, !failure.isEmpty {
          Text(failure)
            .nessaFont(.age)
            .foregroundStyle(NessaColor.removed)
        }

        NessaMessageBox(
          placeholder: values.isRunning ? "Run command" : "Terminal ended",
          text: $commandDraft,
          mode: .singleLine,
          isSendDisabled: !values.isRunning || !values.isConnected,
          onSend: onRunCommand
        )
      }
      .padding(.horizontal, horizontalMargin)
      .padding(.vertical, NessaSpacing.xs)
    }
  }

  private var horizontalMargin: CGFloat {
    placement == .detail ? metrics.detailMargin : metrics.pageMargin
  }
}

// MARK: - Previews

private struct TerminalSessionScreenPreview: View {
  @State private var draft = ""

  private let values = TerminalSessionValues(
    id: "t1",
    title: "zsh — nessa-ios",
    statusText: "Running",
    isRunning: true,
    outputLines: [
      "$ ./scripts/verify_architecture.sh",
      "Architecture verifier passed",
      "$ ./scripts/verify_design_system.sh",
      "Design-system verifier passed",
    ]
  )

  var body: some View {
    TerminalSessionScreen(
      values: values,
      commandDraft: $draft,
      onBack: {},
      onRunCommand: {},
      onInterrupt: {},
      onCloseTerminal: {}
    )
  }
}

#Preview("TerminalSession — Dark") {
  TerminalSessionScreenPreview()
    .preferredColorScheme(.dark)
}

#Preview("TerminalSession — Light") {
  TerminalSessionScreenPreview()
    .preferredColorScheme(.light)
}
