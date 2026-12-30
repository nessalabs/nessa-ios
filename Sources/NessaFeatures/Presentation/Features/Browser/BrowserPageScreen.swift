import NessaDesignSystem
import SwiftUI

/// Pure presentational browser page view supporting both compact detail placement
/// and expanded full-screen browser mode with a multi-tab strip, navigation controls,
/// address field, and edge-to-edge page content.
public struct BrowserPageScreen<PageContent: View>: View {
  @Environment(\.nessaMetrics) private var metrics

  private let tabsState: BrowserTabsState
  @Binding private var addressText: String
  private let onBack: (() -> Void)?
  private let onNavigateBack: () -> Void
  private let onNavigateForward: () -> Void
  private let onReload: () -> Void
  private let onSubmitAddress: () -> Void
  private let onSelectTab: (String) -> Void
  private let onCloseTab: (String) -> Void
  private let onNewTab: () -> Void
  private let onToggleExpand: () -> Void
  private let pageContent: PageContent

  public init(
    tabsState: BrowserTabsState,
    addressText: Binding<String>,
    onBack: (() -> Void)? = nil,
    onNavigateBack: @escaping () -> Void = {},
    onNavigateForward: @escaping () -> Void = {},
    onReload: @escaping () -> Void = {},
    onSubmitAddress: @escaping () -> Void = {},
    onSelectTab: @escaping (String) -> Void = { _ in },
    onCloseTab: @escaping (String) -> Void = { _ in },
    onNewTab: @escaping () -> Void = {},
    onToggleExpand: @escaping () -> Void = {},
    @ViewBuilder pageContent: () -> PageContent
  ) {
    self.tabsState = tabsState
    self._addressText = addressText
    self.onBack = onBack
    self.onNavigateBack = onNavigateBack
    self.onNavigateForward = onNavigateForward
    self.onReload = onReload
    self.onSubmitAddress = onSubmitAddress
    self.onSelectTab = onSelectTab
    self.onCloseTab = onCloseTab
    self.onNewTab = onNewTab
    self.onToggleExpand = onToggleExpand
    self.pageContent = pageContent()
  }

  public var body: some View {
    if let activeTab = tabsState.activeTab {
      if tabsState.isExpanded {
        expandedBrowser(activeTab: activeTab)
      } else {
        compactBrowser(activeTab: activeTab)
      }
    } else {
      NessaEmptyPlace(
        icon: .site,
        title: "Open a page",
        subtitle: "Choose a page from the list or enter an address to browse."
      )
      .background(NessaColor.ground)
    }
  }

  private func compactBrowser(activeTab: BrowserTabValue) -> some View {
    NessaScreenFrame(
      activeTab.title,
      detail: BrowserAddress.short(activeTab.address),
      back: onBack
    ) {
      NessaIconButton(.reload, variant: .quiet, accessibilityLabel: "Reload page", action: onReload)
      NessaIconButton(.split, variant: .quiet, accessibilityLabel: "Expand browser", action: onToggleExpand)
    } content: {
      pageContent
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  private func expandedBrowser(activeTab: BrowserTabValue) -> some View {
    VStack(spacing: 0) {
      VStack(spacing: NessaSpacing.xs) {
        tabStrip
        navigationBar(activeTab: activeTab)
      }
      .padding(.horizontal, metrics.detailMargin)
      .padding(.vertical, NessaSpacing.xs)
      .background(NessaColor.ground)

      Rectangle()
        .fill(NessaColor.hairline)
        .frame(height: 1)

      pageContent
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .background(NessaColor.ground)
  }

  private var tabStrip: some View {
    HStack(spacing: NessaSpacing.xs) {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: NessaSpacing.xs) {
          ForEach(tabsState.tabs) { tab in
            let isSelected = tab.id == tabsState.activeTabID

            HStack(spacing: NessaSpacing.xs) {
              Button {
                onSelectTab(tab.id)
              } label: {
                Text(tab.title)
                  .nessaFont(isSelected ? .textSemibold : .secondLine)
                  .foregroundStyle(isSelected ? NessaColor.ink : NessaColor.quietInk)
                  .lineLimit(1)
              }
              .buttonStyle(.plain)

              Button {
                onCloseTab(tab.id)
              } label: {
                NessaIcon(.close, size: 12, weight: 1.8)
                  .foregroundStyle(NessaColor.quietInk)
                  .frame(width: 20, height: 20)
                  .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .accessibilityLabel("Close tab \(tab.title)")
            }
            .padding(.horizontal, NessaSpacing.sm)
            .frame(minHeight: metrics.segmentHeight)
            .background(isSelected ? NessaColor.lit : NessaColor.surface, in: Capsule())
          }
        }
      }

      NessaIconButton(.plus, variant: .filled, accessibilityLabel: "New tab", size: 32, action: onNewTab)
    }
  }

  private func navigationBar(activeTab: BrowserTabValue) -> some View {
    HStack(spacing: NessaSpacing.xs) {
      NessaIconButton(.chevronLeft, variant: .quiet, accessibilityLabel: "Back", action: onNavigateBack)
        .disabled(!activeTab.canGoBack)

      NessaIconButton(.chevronRight, variant: .quiet, accessibilityLabel: "Forward", action: onNavigateForward)
        .disabled(!activeTab.canGoForward)

      NessaIconButton(.reload, variant: .quiet, accessibilityLabel: "Reload", action: onReload)

      NessaField(
        "Enter an address",
        text: $addressText,
        leadingIcon: .site,
        clearAccessibilityLabel: "Clear address",
        onSubmit: onSubmitAddress
      )

      NessaIconButton(.split, variant: .selected, accessibilityLabel: "Collapse browser", action: onToggleExpand)
    }
  }
}

// MARK: - Previews

private struct BrowserPageScreenPreview: View {
  @State private var tabsState: BrowserTabsState
  @State private var address = "http://localhost:3000"

  init(expanded: Bool) {
    var state = BrowserTabsState()
    state.open(address: "http://localhost:3000", title: "Localhost preview", id: "t1")
    state.open(address: "https://github.com/nessalabs/nessa-ios", title: "nessa-ios", id: "t2")
    state.select("t1")
    state.setExpanded(expanded)
    _tabsState = State(initialValue: state)
  }

  var body: some View {
    BrowserPageScreen(
      tabsState: tabsState,
      addressText: $address,
      onBack: {},
      onSelectTab: { tabsState.select($0) },
      onCloseTab: { tabsState.close($0) },
      onNewTab: { tabsState.open(address: "https://example.com", title: "New tab") },
      onToggleExpand: { tabsState.setExpanded(!tabsState.isExpanded) }
    ) {
      NessaEmptyPlace(
        icon: .site,
        title: tabsState.activeTab?.title ?? "Web page",
        subtitle: tabsState.activeTab?.address
      )
    }
  }
}

#Preview("BrowserPage — Compact (Dark)") {
  BrowserPageScreenPreview(expanded: false)
    .preferredColorScheme(.dark)
}

#Preview("BrowserPage — Expanded Multi-Tab (Dark)") {
  BrowserPageScreenPreview(expanded: true)
    .preferredColorScheme(.dark)
}

#Preview("BrowserPage — Expanded Multi-Tab (Light)") {
  BrowserPageScreenPreview(expanded: true)
    .preferredColorScheme(.light)
}
