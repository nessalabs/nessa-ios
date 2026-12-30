import NessaDesignSystem
import SwiftUI

/// Pure presentational screen listing a project's running and finished terminals.
public struct TerminalsScreen: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.nessaScreenPlacement) private var placement

  private let values: TerminalsScreenValues
  private let onSelectTerminal: (String) -> Void
  private let onNewTerminal: () -> Void
  private let onClose: (String) -> Void
  private let onRetry: () -> Void

  public init(
    values: TerminalsScreenValues,
    onSelectTerminal: @escaping (String) -> Void = { _ in },
    onNewTerminal: @escaping () -> Void = {},
    onClose: @escaping (String) -> Void = { _ in },
    onRetry: @escaping () -> Void = {}
  ) {
    self.values = values
    self.onSelectTerminal = onSelectTerminal
    self.onNewTerminal = onNewTerminal
    self.onClose = onClose
    self.onRetry = onRetry
  }

  public var body: some View {
    NessaScreenFrame("Terminal") {
      if values.canCreate {
        NessaIconButton(.plus, variant: .filled, accessibilityLabel: "New terminal", action: onNewTerminal)
      }
    } content: {
      if values.isEmpty, let errorMessage = values.errorMessage {
        NessaEmptyPlace(
          icon: .terminal,
          title: "Couldn't load terminals",
          subtitle: errorMessage,
          actionTitle: "Try again",
          action: onRetry
        )
      } else if values.isEmpty && !values.isLoading {
        NessaEmptyPlace(
          icon: .terminal,
          title: "No terminals yet",
          subtitle: "Start a terminal to run commands on your workstation.",
          actionTitle: values.canCreate ? "New terminal" : nil,
          action: values.canCreate ? onNewTerminal : nil
        )
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: metrics.groupGap) {
            if let errorMessage = values.errorMessage {
              Text(errorMessage).nessaFont(.secondLine).foregroundStyle(NessaColor.quietInk)
            }
            if !values.running.isEmpty {
              NessaFoldingGroup(title: "Running", items: values.running) { terminal in
                terminalRow(terminal)
              }
            }

            if !values.finished.isEmpty {
              NessaFoldingGroup(title: "Finished", items: values.finished) { terminal in
                terminalRow(terminal)
              }
            }
          }
          .padding(.horizontal, horizontalMargin)
          .padding(.vertical, NessaSpacing.md)
        }
      }
    }
  }

  private var horizontalMargin: CGFloat {
    placement == .detail ? metrics.detailMargin : metrics.pageMargin
  }

  private func terminalRow(_ terminal: TerminalRowValue) -> some View {
    Button {
      onSelectTerminal(terminal.id)
    } label: {
      NessaListRow(
        title: terminal.title,
        detail: terminal.outcomeText,
        trailingText: terminal.ageText,
        isSelected: values.selectedTerminalID == terminal.id
      ) {
        NessaIcon(.terminal, size: NessaIconStyle.mark)
          .foregroundStyle(terminal.isRunning ? NessaColor.ink : NessaColor.quietInk)
      }
    }
    .buttonStyle(.nessaPress)
    .contextMenu {
      Button(terminal.isRunning ? "Stop and close" : "Close", role: .destructive) {
        onClose(terminal.id)
      }
    }
  }
}

// MARK: - Previews

private let sampleTerminalsValues = TerminalsScreenValues(
  running: [
    .init(id: "t1", title: "swift test --filter NessaFeaturesTests", outcomeText: "Running", ageText: "2m", isRunning: true),
  ],
  finished: [
    .init(id: "t2", title: "./scripts/verify.sh", outcomeText: "Ended cleanly", ageText: "14m", isRunning: false, exitStatus: 0),
    .init(id: "t3", title: "xcodebuild build", outcomeText: "Ended with code 65", ageText: "1h", isRunning: false, exitStatus: 65),
  ],
  selectedTerminalID: "t1"
)

#Preview("Terminals — Dark") {
  TerminalsScreen(values: sampleTerminalsValues)
    .preferredColorScheme(.dark)
}

#Preview("Terminals — Light") {
  TerminalsScreen(values: sampleTerminalsValues)
    .preferredColorScheme(.light)
}

#Preview("Terminals — Empty") {
  TerminalsScreen(values: TerminalsScreenValues())
    .preferredColorScheme(.dark)
}
