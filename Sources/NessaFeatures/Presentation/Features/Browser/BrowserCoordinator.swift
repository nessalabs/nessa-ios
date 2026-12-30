import NessaDesignSystem
import SwiftUI

/// Coordinator bridging ``ProjectPageContext``, ``BrowserGateway``, and per-tab ``PageModel``s
/// to ``NessaBrowserScreen`` and ``BrowserPageScreen``.
struct BrowserCoordinator: View {
  private let context: ProjectPageContext
  private let onBack: (() -> Void)?

  @State private var entries: [BrowserPageEntry] = []
  @State private var isLoading = true
  @State private var errorMessage: String?
  @State private var query = ""
  @State private var addressBarText = ""
  @State private var tabsState = BrowserTabsState()
  @State private var pageModels: [String: PageModel] = [:]

  init(context: ProjectPageContext, onBack: (() -> Void)? = nil) {
    self.context = context
    self.onBack = onBack
  }

  var body: some View {
    Group {
      if let activeTab = tabsState.activeTab, let model = pageModels[activeTab.id] {
        BrowserPageScreen(
          tabsState: synchronizedTabsState(activeTab: activeTab, model: model),
          addressText: $addressBarText,
          onBack: {
            tabsState.setExpanded(false)
            tabsState.close(activeTab.id)
            pageModels.removeValue(forKey: activeTab.id)
          },
          onNavigateBack: { model.view.goBack() },
          onNavigateForward: { model.view.goForward() },
          onReload: { model.view.reload() },
          onSubmitAddress: { navigateActiveTab(to: addressBarText) },
          onSelectTab: { id in
            tabsState.select(id)
            if let next = tabsState.activeTab {
              addressBarText = next.address
            }
          },
          onCloseTab: { id in
            tabsState.close(id)
            pageModels.removeValue(forKey: id)
            addressBarText = tabsState.activeTab?.address ?? ""
          },
          onNewTab: {
            openAddress("about:blank", title: "New tab")
          },
          onToggleExpand: {
            tabsState.setExpanded(!tabsState.isExpanded)
          }
        ) {
          PageWebView(view: model.view)
        }
      } else {
        NessaBrowserScreen(
          values: BrowserScreenValues.build(
            from: entries,
            matching: query,
            selectedAddress: tabsState.activeTab?.address,
            isLoading: isLoading,
            errorMessage: errorMessage
          ),
          query: $query,
          onBack: onBack,
          onSelectPage: { address in
            openAddress(address, title: nil)
          },
          onSubmitAddress: {
            guard let url = BrowserAddress.url(for: query) else { return }
            openAddress(url.absoluteString, title: nil)
            query = ""
          },
          onRefresh: {
            Task { await loadPages() }
          }
        )
      }
    }
    .task(id: context.project.channelId) {
      await loadPages()
    }
  }

  private func synchronizedTabsState(activeTab: BrowserTabValue, model: PageModel) -> BrowserTabsState {
    var copy = tabsState
    copy.updateActiveTab(
      title: model.title.isEmpty ? activeTab.title : model.title,
      address: model.address?.absoluteString ?? activeTab.address,
      canGoBack: model.canGoBack,
      canGoForward: model.canGoForward,
      isLoading: model.loading
    )
    return copy
  }

  private func loadPages() async {
    guard let browser = context.place.work.browser else {
      isLoading = false
      errorMessage = WorkCopy.notOffered
      return
    }
    isLoading = true
    errorMessage = nil
    do {
      let computer = try await browser.pages(of: context.project.channelId)
      let phone = context.place.store.visitedPages(in: context.project.channelId)
      entries = BrowserPageEntry.joined(computer, phone)
      isLoading = false
    } catch {
      if !Task.isCancelled {
        isLoading = false
        errorMessage = WorkCopy.reason(error)
      }
    }
  }

  private func openAddress(_ address: String, title: String?) {
    let tab = tabsState.open(address: address, title: title)
    addressBarText = tab.address
    let model = pageModels[tab.id] ?? PageModel(
      project: context.project.channelId,
      browser: context.place.work.browser
    )
    pageModels[tab.id] = model
    if let url = URL(string: tab.address) {
      model.open(url)
    }
  }

  private func navigateActiveTab(to rawAddress: String) {
    guard let activeTab = tabsState.activeTab,
          let model = pageModels[activeTab.id],
          let url = BrowserAddress.url(for: rawAddress)
    else {
      return
    }
    addressBarText = url.absoluteString
    tabsState.updateActiveTab(address: url.absoluteString)
    model.open(url)
  }
}
