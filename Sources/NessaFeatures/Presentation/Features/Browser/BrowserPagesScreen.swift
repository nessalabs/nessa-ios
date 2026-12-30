import NessaDesignSystem
import SwiftUI

/// The pages open on the computer and those seen earlier; one opens in ``BrowserScreen``.
public struct BrowserPagesScreen<Mark: View>: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.nessaScreenPlacement) private var placement

  private let values: BrowserScreenValues
  @Binding private var query: String
  private let onSelectPage: (String) -> Void
  private let onSubmitAddress: () -> Void
  private let onRefresh: () async -> Void
  private let mark: (BrowserPageRowValue) -> Mark

  public init(
    values: BrowserScreenValues,
    query: Binding<String>,
    onSelectPage: @escaping (String) -> Void = { _ in },
    onSubmitAddress: @escaping () -> Void = {},
    onRefresh: @escaping () async -> Void = {},
    @ViewBuilder mark: @escaping (BrowserPageRowValue) -> Mark
  ) {
    self.values = values
    self._query = query
    self.onSelectPage = onSelectPage
    self.onSubmitAddress = onSubmitAddress
    self.onRefresh = onRefresh
    self.mark = mark
  }

  public var body: some View {
    NessaScreenFrame("Browser") {
      EmptyView()
    } content: {
      if values.isEmpty, let errorMessage = values.errorMessage {
        NessaEmptyPlace(
          icon: .site,
          title: "Couldn't load pages",
          subtitle: errorMessage,
          actionTitle: "Try again",
          action: { Task { await onRefresh() } }
        )
      } else if values.isEmpty && !values.isLoading {
        NessaEmptyPlace(
          icon: .site,
          title: "No pages open",
          subtitle: "Enter an address below or open a page on your workstation.",
          refresh: onRefresh
        )
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: metrics.groupGap) {
            if let errorMessage = values.errorMessage {
              Text(errorMessage).nessaFont(.secondLine).foregroundStyle(NessaColor.quietInk)
            }
            if !values.openPages.isEmpty {
              NessaFoldingGroup(title: "Open on computer", items: values.openPages) { page in
                pageRow(page)
              }
            }

            if !values.visitedPages.isEmpty {
              NessaFoldingGroup(title: "Visited earlier", items: values.visitedPages) { page in
                pageRow(page)
              }
            }
          }
          .padding(.horizontal, horizontalMargin)
          .padding(.vertical, NessaSpacing.md)
        }
        .nessaPullToRefresh { await onRefresh() }
      }
    } foot: {
      NessaField(
        "Search or enter an address",
        text: $query,
        leadingIcon: .search,
        clearAccessibilityLabel: "Clear address",
        onSubmit: onSubmitAddress
      )
      .browserAddressInput()
      .padding(.horizontal, horizontalMargin)
      .padding(.vertical, NessaSpacing.xs)
      .messagesBarGround()
    }
  }

  private var horizontalMargin: CGFloat {
    placement == .detail ? metrics.detailMargin : metrics.pageMargin
  }

  private func pageRow(_ page: BrowserPageRowValue) -> some View {
    Button {
      onSelectPage(page.address)
    } label: {
      NessaListRow(
        title: page.title,
        detail: page.shortAddress,
        trailingText: page.timeText ?? "",
        isSelected: values.selectedAddress == page.address
      ) {
        mark(page)
      }
    }
    .buttonStyle(.nessaPress)
  }
}

// MARK: - Previews

private struct BrowserPagesScreenPreview: View {
  @State private var query = ""

  private let values = BrowserScreenValues(
    openPages: [
      .init(id: "1", title: "Localhost preview", address: "http://localhost:3000", shortAddress: "localhost:3000", isOpenOnComputer: true),
      .init(id: "2", title: "Nessa iOS PR #42", address: "https://github.com/nessalabs/nessa-ios/pull/42", shortAddress: "github.com", isOpenOnComputer: true),
    ],
    visitedPages: [
      .init(id: "3", title: "SwiftUI Documentation", address: "https://developer.apple.com/documentation/swiftui", shortAddress: "developer.apple.com", timeText: "10:15 AM", isOpenOnComputer: false),
    ],
    selectedAddress: "http://localhost:3000"
  )

  var body: some View {
    BrowserPagesScreen(values: values, query: $query) { _ in NessaIcon(.site, size: NessaIconStyle.mark) }
  }
}

#Preview("Browser — Dark") {
  BrowserPagesScreenPreview()
    .preferredColorScheme(.dark)
}

#Preview("Browser — Light") {
  BrowserPagesScreenPreview()
    .preferredColorScheme(.light)
}

#Preview("Browser — Empty") {
  BrowserPagesScreen(values: BrowserScreenValues(), query: .constant("")) { _ in EmptyView() }
    .preferredColorScheme(.dark)
}
