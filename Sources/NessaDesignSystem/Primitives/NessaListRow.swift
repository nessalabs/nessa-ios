import SwiftUI

/// Slot-based list row used across tabs, projects, chats, files, and settings.
///
/// Adapts its minimum height and corner radius from `\.nessaMetrics` and grows cleanly
/// with Dynamic Type.
public struct NessaListRow<Leading: View, Trailing: View>: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  private let title: String
  private let detail: String?
  private let isSelected: Bool
  private let leading: Leading
  private let trailing: Trailing

  public init(
    title: String,
    detail: String? = nil,
    isSelected: Bool = false,
    @ViewBuilder leading: () -> Leading,
    @ViewBuilder trailing: () -> Trailing
  ) {
    self.title = title
    self.detail = detail
    self.isSelected = isSelected
    self.leading = leading()
    self.trailing = trailing()
  }

  public var body: some View {
    let shape = RoundedRectangle(cornerRadius: metrics.rowRadius, style: .continuous)

    HStack(alignment: .center, spacing: NessaSpacing.sm) {
      if Leading.self != EmptyView.self {
        leading
      }

      VStack(alignment: .leading, spacing: NessaSpacing.xxs / 2) {
        Text(title)
          .nessaFont(.text)
          .foregroundStyle(NessaColor.ink)
          .multilineTextAlignment(.leading)
          .lineLimit(lines)

        if let detail, !detail.isEmpty {
          Text(detail)
            .nessaFont(.secondLine)
            .foregroundStyle(NessaColor.quietInk)
            .multilineTextAlignment(.leading)
            .lineLimit(lines)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      if Trailing.self != EmptyView.self {
        trailing
      }
    }
    .padding(.horizontal, NessaSpacing.sm)
    .padding(.vertical, NessaSpacing.xs)
    .frame(maxWidth: .infinity, minHeight: metrics.rowMinHeight, alignment: .leading)
    .background(isSelected ? NessaColor.selected : Color.clear, in: shape)
    .contentShape(shape)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    // Words start where the page's title does; only the lit ground reaches further out.
    .padding(.horizontal, -NessaSpacing.sm)
  }

  /// A list keeps one row height; only very large text may take more.
  private var lines: Int? { dynamicTypeSize.isAccessibilitySize ? nil : 1 }
}

extension NessaListRow where Leading == EmptyView, Trailing == EmptyView {
  public init(
    title: String,
    detail: String? = nil,
    isSelected: Bool = false
  ) {
    self.init(
      title: title,
      detail: detail,
      isSelected: isSelected,
      leading: { EmptyView() },
      trailing: { EmptyView() }
    )
  }
}

extension NessaListRow where Leading == EmptyView {
  public init(
    title: String,
    detail: String? = nil,
    isSelected: Bool = false,
    @ViewBuilder trailing: () -> Trailing
  ) {
    self.init(
      title: title,
      detail: detail,
      isSelected: isSelected,
      leading: { EmptyView() },
      trailing: trailing
    )
  }
}

extension NessaListRow where Trailing == EmptyView {
  public init(
    title: String,
    detail: String? = nil,
    isSelected: Bool = false,
    @ViewBuilder leading: () -> Leading
  ) {
    self.init(
      title: title,
      detail: detail,
      isSelected: isSelected,
      leading: leading,
      trailing: { EmptyView() }
    )
  }
}

extension NessaListRow where Trailing == NessaCountLabel {
  public init(
    title: String,
    detail: String? = nil,
    trailingText: String,
    isSelected: Bool = false,
    @ViewBuilder leading: () -> Leading
  ) {
    self.init(
      title: title,
      detail: detail,
      isSelected: isSelected,
      leading: leading,
      trailing: { NessaCountLabel(trailingText) }
    )
  }
}

extension NessaListRow where Leading == EmptyView, Trailing == NessaCountLabel {
  public init(
    title: String,
    detail: String? = nil,
    trailingText: String,
    isSelected: Bool = false
  ) {
    self.init(
      title: title,
      detail: detail,
      isSelected: isSelected,
      leading: { EmptyView() },
      trailing: { NessaCountLabel(trailingText) }
    )
  }
}

// MARK: - Previews

private struct NessaListRowPreview: View {
  var body: some View {
    VStack(spacing: NessaSpacing.xs) {
      NessaListRow(
        title: "Rebuild iOS primitives",
        detail: "Running verification checks",
        trailingText: "2m",
        isSelected: true
      ) {
        NessaIcon(.chat, size: 20)
          .foregroundStyle(NessaColor.ink)
      }

      NessaListRow(
        title: "NessaDesignSystem",
        detail: "14 files changed",
        trailingText: "18m"
      ) {
        NessaIcon(.folder, size: 20)
          .foregroundStyle(NessaColor.quietInk)
      }

      NessaListRow(title: "Appearance", trailingText: "System")

      NessaListRow(title: "Plain row without detail or slots")
    }
    .padding(NessaSpacing.md)
    .background(NessaColor.ground)
  }
}

#Preview("ListRow — Dark") {
  NessaListRowPreview()
    .preferredColorScheme(.dark)
}

#Preview("ListRow — Light") {
  NessaListRowPreview()
    .preferredColorScheme(.light)
}

#Preview("ListRow — Accessibility XXL") {
  NessaListRowPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}

#Preview("ListRow — Long Text") {
  NessaListRow(
    title: "Refactor navigation coordinator and workspace shells to preserve active drafts across folding transitions",
    detail: "Updated PhoneShell, WorkspaceShell, and ClosedDuoShell with shared HomePaths state",
    trailingText: "12m",
    isSelected: true
  ) {
    NessaIcon(.branch, size: 20)
      .foregroundStyle(NessaColor.quietInk)
  }
  .padding(NessaSpacing.md)
  .background(NessaColor.ground)
  .preferredColorScheme(.dark)
}
