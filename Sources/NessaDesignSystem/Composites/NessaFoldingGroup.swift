import SwiftUI

/// Foldable section group with a ``NessaGroupTitle`` header, optional chevron toggle,
/// and optional truncation (`"Show more"` / `"Show all N"`) after `initialLimit` items. Where
/// `items` are only the first of `totalCount`, `onShowAll` brings more of them.
public struct NessaFoldingGroup<Item: Identifiable, RowContent: View>: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @State private var isExpanded: Bool
  @State private var isShowingAll = false

  private let title: String
  private let items: [Item]
  private let totalCount: Int
  private let initialLimit: Int?
  private let isFoldable: Bool
  private let showAllLabel: ((Int) -> String)?
  private let onShowAll: (() -> Void)?
  private let rowContent: (Item) -> RowContent

  public init(
    title: String,
    items: [Item],
    totalCount: Int? = nil,
    initialLimit: Int? = nil,
    isFoldable: Bool = true,
    initiallyExpanded: Bool = true,
    showAllLabel: ((Int) -> String)? = nil,
    onShowAll: (() -> Void)? = nil,
    @ViewBuilder rowContent: @escaping (Item) -> RowContent
  ) {
    self.title = title
    self.items = items
    self.totalCount = max(totalCount ?? 0, items.count)
    self.initialLimit = initialLimit.map { max($0, 1) }
    self.isFoldable = isFoldable
    self._isExpanded = State(initialValue: initiallyExpanded)
    self.showAllLabel = showAllLabel
    self.onShowAll = onShowAll
    self.rowContent = rowContent
  }

  public var body: some View {
    if !items.isEmpty {
      VStack(alignment: .leading, spacing: NessaSpacing.xs) {
        header

        if isExpanded {
          VStack(spacing: NessaSpacing.rowGap) {
            ForEach(visibleItems) { item in
              rowContent(item)
            }
          }

          if isTruncated {
            Button {
              if let onShowAll {
                onShowAll()
              } else {
                withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
                  isShowingAll = true
                }
              }
            } label: {
              Text(resolvedShowAllLabel)
                .nessaFont(.secondLine)
                .foregroundStyle(NessaColor.quietInk)
                .frame(maxWidth: .infinity, minHeight: metrics.minTapTarget, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.nessaPress)
          }
        }
      }
    }
  }

  @ViewBuilder
  private var header: some View {
    if isFoldable {
      Button {
        withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
          isExpanded.toggle()
        }
      } label: {
        HStack(spacing: NessaSpacing.xs) {
          NessaGroupTitle(title, count: totalCount)
          NessaIcon(.chevronDown, size: 15)
            .foregroundStyle(NessaColor.quietInk)
            .rotationEffect(.degrees(isExpanded ? 0 : -90))
        }
        .frame(minHeight: metrics.minTapTarget)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("\(title), \(totalCount)")
      .accessibilityHint(isExpanded ? "Collapses group" : "Expands group")
    } else {
      NessaGroupTitle(title, count: totalCount)
    }
  }

  private var visibleItems: [Item] {
    guard let initialLimit, !isShowingAll, items.count > initialLimit else {
      return items
    }
    return Array(items.prefix(initialLimit))
  }

  private var isTruncated: Bool {
    if totalCount > items.count { return true }
    guard let initialLimit, !isShowingAll else { return false }
    return items.count > initialLimit
  }

  private var resolvedShowAllLabel: String {
    if let showAllLabel {
      return showAllLabel(totalCount)
    }
    return "Show all \(totalCount)"
  }
}

// MARK: - Previews

private struct NessaFoldingGroupPreview: View {
  private struct DemoRow: Identifiable {
    let id: String
    let title: String
    let detail: String
    let age: String
  }

  private let rows: [DemoRow] = (1...8).map { index in
    DemoRow(
      id: "row-\(index)",
      title: "Agent session \(index)",
      detail: "Working on design system step \(index)",
      age: "\(index)m"
    )
  }

  var body: some View {
    ScrollView {
      VStack(spacing: NessaSpacing.lg) {
        NessaFoldingGroup(title: "Working now", items: rows, initialLimit: 5) { row in
          NessaListRow(title: row.title, detail: row.detail, trailingText: row.age)
        }

        NessaFoldingGroup(title: "Empty group", items: [DemoRow]()) { row in
          NessaListRow(title: row.title)
        }
      }
      .padding(NessaSpacing.md)
    }
    .background(NessaColor.ground)
  }
}

#Preview("FoldingGroup — Dark") {
  NessaFoldingGroupPreview()
    .preferredColorScheme(.dark)
}

#Preview("FoldingGroup — Light") {
  NessaFoldingGroupPreview()
    .preferredColorScheme(.light)
}

#Preview("FoldingGroup — Accessibility XXL") {
  NessaFoldingGroupPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}
