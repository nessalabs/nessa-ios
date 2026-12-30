import NessaDesignSystem
import SwiftUI

/// Pure presentational screen listing pages open on the computer and pages visited earlier.
///
/// Named `NessaBrowserScreen` while legacy `Work/Browser/BrowserScreen` remains in the
/// module until Step 10 cleanup.
public struct NessaBrowserScreen: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.nessaScreenPlacement) private var placement

  private let values: BrowserScreenValues
  @Binding private var query: String
  private let onBack: (() -> Void)?
  private let onSelectPage: (String) -> Void
  private let onSubmitAddress: () -> Void
  private let onRefresh: () -> Void

  public init(
    values: BrowserScreenValues,
    query: Binding<String>,
    onBack: (() -> Void)? = nil,
    onSelectPage: @escaping (String) -> Void = { _ in },
    onSubmitAddress: @escaping () -> Void = {},
    onRefresh: @escaping () -> Void = {}
  ) {
    self.values = values
    self._query = query
    self.onBack = onBack
    self.onSelectPage = onSelectPage
    self.onSubmitAddress = onSubmitAddress
    self.onRefresh = onRefresh
  }

  public var body: some View {
    NessaScreenFrame("Browser", back: onBack) {
      NessaIconButton(.reload, variant: .quiet, accessibilityLabel: "Refresh pages", action: onRefresh)
    } content: {
      if let errorMessage = values.errorMessage {
        NessaEmptyPlace(
          icon: .site,
          title: "Couldn't load pages",
          subtitle: errorMessage,
          actionTitle: "Try again",
          action: onRefresh
        )
      } else if values.isEmpty && !values.isLoading {
        NessaEmptyPlace(
          icon: .site,
          title: "No pages open",
          subtitle: "Enter an address below or open a page on your workstation."
        )
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: metrics.groupGap) {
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
      }
    } foot: {
      NessaField(
        "Search or enter an address",
        text: $query,
        leadingIcon: .search,
        clearAccessibilityLabel: "Clear address",
        onSubmit: onSubmitAddress
      )
      .padding(.horizontal, horizontalMargin)
      .padding(.vertical, NessaSpacing.xs)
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
        NessaIcon(.site, size: 18)
          .foregroundStyle(page.isOpenOnComputer ? NessaColor.ink : NessaColor.quietInk)
      }
    }
    .buttonStyle(.plain)
  }
}

// MARK: - Previews

private struct NessaBrowserScreenPreview: View {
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
    NessaBrowserScreen(values: values, query: $query)
  }
}

#Preview("Browser — Dark") {
  NessaBrowserScreenPreview()
    .preferredColorScheme(.dark)
}

#Preview("Browser — Light") {
  NessaBrowserScreenPreview()
    .preferredColorScheme(.light)
}

#Preview("Browser — Empty") {
  NessaBrowserScreen(values: BrowserScreenValues(), query: .constant(""))
    .preferredColorScheme(.dark)
}
