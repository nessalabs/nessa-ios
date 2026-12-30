import SwiftUI

/// Sheet and floating panel chrome with a title, optional subtitle, optional
/// expand/collapse toggle, close button, and content slot on `NessaColor.sheet`.
public struct NessaSheetFrame<Content: View>: View {
  @Environment(\.nessaMetrics) private var metrics

  private let title: String
  private let subtitle: String?
  private let isExpanded: Bool
  private let onToggleExpand: (() -> Void)?
  private let onClose: () -> Void
  private let content: Content

  public init(
    title: String,
    subtitle: String? = nil,
    isExpanded: Bool = false,
    onToggleExpand: (() -> Void)? = nil,
    onClose: @escaping () -> Void,
    @ViewBuilder content: () -> Content
  ) {
    self.title = title
    self.subtitle = subtitle
    self.isExpanded = isExpanded
    self.onToggleExpand = onToggleExpand
    self.onClose = onClose
    self.content = content()
  }

  public var body: some View {
    let shape = RoundedRectangle(cornerRadius: metrics.sheetRadius, style: .continuous)

    VStack(spacing: 0) {
      header
      Rectangle()
        .fill(NessaColor.hairline)
        .frame(height: 1)
      content
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .background(NessaColor.sheet, in: shape)
    .clipShape(shape)
  }

  private var header: some View {
    HStack(alignment: .center, spacing: NessaSpacing.sm) {
      VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
        Text(title)
          .nessaFont(.pageTitle)
          .foregroundStyle(NessaColor.ink)

        if let subtitle, !subtitle.isEmpty {
          Text(subtitle)
            .nessaFont(.secondLine)
            .foregroundStyle(NessaColor.quietInk)
        }
      }

      Spacer(minLength: NessaSpacing.xs)

      HStack(spacing: NessaSpacing.xs) {
        if let onToggleExpand {
          NessaIconButton(
            .split,
            variant: isExpanded ? .selected : .filled,
            accessibilityLabel: isExpanded ? "Collapse panel" : "Expand panel",
            action: onToggleExpand
          )
        }

        NessaIconButton(
          .close,
          variant: .filled,
          accessibilityLabel: "Close",
          action: onClose
        )
      }
    }
    .padding(.horizontal, metrics.pageMargin)
    .padding(.vertical, NessaSpacing.sm)
  }
}

// MARK: - Previews

private struct NessaSheetFramePreview: View {
  @State private var isExpanded = false

  var body: some View {
    NessaSheetFrame(
      title: "Tool calls",
      subtitle: "Read 5 files, ran 2 checks",
      isExpanded: isExpanded,
      onToggleExpand: { isExpanded.toggle() },
      onClose: {}
    ) {
      VStack(alignment: .leading, spacing: NessaSpacing.sm) {
        NessaListRow(title: "Read Colors.swift", detail: "179 lines", trailingText: "0.2s") {
          NessaIcon(.file, size: 18)
            .foregroundStyle(NessaColor.quietInk)
        }
        NessaListRow(title: "Run verify_design_system.sh", detail: "Passed with 0 issues", trailingText: "0.8s") {
          NessaIcon(.terminal, size: 18)
            .foregroundStyle(NessaColor.quietInk)
        }
      }
      .padding(NessaSpacing.md)
    }
    .padding(NessaSpacing.md)
    .background(NessaColor.ground)
  }
}

#Preview("SheetFrame — Dark") {
  NessaSheetFramePreview()
    .preferredColorScheme(.dark)
}

#Preview("SheetFrame — Light") {
  NessaSheetFramePreview()
    .preferredColorScheme(.light)
}

#Preview("SheetFrame — Duo") {
  NessaSheetFramePreview()
    .environment(\.nessaMetrics, .duo)
    .preferredColorScheme(.dark)
}

#Preview("SheetFrame — Accessibility XXL") {
  NessaSheetFramePreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}
