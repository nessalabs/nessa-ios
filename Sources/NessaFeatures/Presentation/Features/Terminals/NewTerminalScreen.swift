import NessaDesignSystem
import SwiftUI

/// Sheet screen for starting a new terminal inside ``NessaSheetFrame``.
public struct NewTerminalScreen: View {
  @Environment(\.nessaMetrics) private var metrics

  private let values: NewTerminalValues
  @Binding private var titleDraft: String
  @Binding private var initialCommand: String
  private let onCreate: () -> Void
  private let onClose: () -> Void

  public init(
    values: NewTerminalValues,
    titleDraft: Binding<String>,
    initialCommand: Binding<String>,
    onCreate: @escaping () -> Void,
    onClose: @escaping () -> Void
  ) {
    self.values = values
    self._titleDraft = titleDraft
    self._initialCommand = initialCommand
    self.onCreate = onCreate
    self.onClose = onClose
  }

  public var body: some View {
    NessaSheetFrame(
      title: "New terminal",
      subtitle: values.workingFolder,
      onClose: onClose
    ) {
      VStack(alignment: .leading, spacing: NessaSpacing.md) {
        NessaPropertyList(items: [
          .init(id: "folder", label: "Folder", value: values.workingFolder),
        ])

        VStack(alignment: .leading, spacing: NessaSpacing.xs) {
          NessaGroupTitle("Name (optional)")
          NessaField("e.g. Build & tests", text: $titleDraft, leadingIcon: .terminal)
        }

        VStack(alignment: .leading, spacing: NessaSpacing.xs) {
          NessaGroupTitle("Initial command (optional)")
          NessaField("e.g. swift test", text: $initialCommand, leadingIcon: .terminal) {
            if !values.isCreating {
              onCreate()
            }
          }
          .commandInput()
        }

        if let errorMessage = values.errorMessage, !errorMessage.isEmpty {
          Text(errorMessage)
            .nessaFont(.secondLine)
            .foregroundStyle(NessaColor.removed)
        }

        NessaMainButton(
          values.isCreating ? "Starting…" : "Start terminal",
          variant: .primary,
          action: onCreate
        )
        .disabled(values.isCreating)
      }
      .padding(metrics.pageMargin)
    }
  }
}

// MARK: - Previews

private struct NewTerminalScreenPreview: View {
  @State private var title = ""
  @State private var command = ""

  var body: some View {
    NewTerminalScreen(
      values: NewTerminalValues(workingFolder: "nessa-ios"),
      titleDraft: $title,
      initialCommand: $command,
      onCreate: {},
      onClose: {}
    )
    .padding(NessaSpacing.md)
    .background(NessaColor.ground)
  }
}

#Preview("NewTerminal — Dark") {
  NewTerminalScreenPreview()
    .preferredColorScheme(.dark)
}

#Preview("NewTerminal — Light") {
  NewTerminalScreenPreview()
    .preferredColorScheme(.light)
}
