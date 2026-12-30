import NessaDesignSystem
import SwiftUI

/// One-line quiet summary of a group of tool calls inside a chat transcript.
struct ToolCallsSummaryRow: View {
  @Environment(\.nessaMetrics) private var metrics

  let group: ChatToolGroupValue
  let onOpen: () -> Void

  var body: some View {
    Button(action: onOpen) {
      HStack(spacing: NessaSpacing.xs) {
        NessaIcon(.layers, size: 16)
          .foregroundStyle(NessaColor.quietInk)

        Text(group.summaryText)
          .nessaFont(.secondLine)
          .foregroundStyle(NessaColor.quietInk)
          .lineLimit(1)

        NessaIcon(.chevronRight, size: 14)
          .foregroundStyle(NessaColor.quietInk)

        Spacer(minLength: 0)
      }
      .padding(.horizontal, NessaSpacing.xs)
      .frame(minHeight: metrics.minTapTarget)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel(group.summaryText)
    .accessibilityHint("Opens tool call details")
  }
}
