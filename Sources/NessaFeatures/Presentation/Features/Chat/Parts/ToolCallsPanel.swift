import NessaDesignSystem
import SwiftUI

/// Sheet or floating bottom panel listing each tool call in a ``ChatToolGroupValue``.
struct ToolCallsPanel: View {
  let group: ChatToolGroupValue
  let isExpanded: Bool
  let onToggleExpand: (() -> Void)?
  let onClose: () -> Void

  var body: some View {
    NessaSheetFrame(
      title: "Tool calls",
      subtitle: group.summaryText,
      isExpanded: isExpanded,
      onToggleExpand: onToggleExpand,
      onClose: onClose
    ) {
      if group.calls.isEmpty {
        NessaEmptyPlace(icon: .layers, title: "No tool calls")
      } else {
        ScrollView {
          VStack(spacing: NessaSpacing.xs) {
            ForEach(group.calls) { call in
              NessaListRow(
                title: call.title,
                detail: call.detail,
                trailingText: call.duration ?? ""
              ) {
                NessaIcon(call.kind.icon, size: 18)
                  .foregroundStyle(NessaColor.quietInk)
              }
            }
          }
          .padding(NessaSpacing.md)
        }
      }
    }
  }
}
