import SwiftUI

/// Coordinator of a project's pages: those open on the computer and those seen on this phone.
/// A page opens as a place of its own.
struct BrowserCoordinator: View {
  let context: ProjectPageContext

  @State private var entries: [BrowserPageEntry] = []
  @State private var isLoading = true
  @State private var errorMessage: String?
  @State private var query = ""

  var body: some View {
    BrowserPagesScreen(
      values: BrowserScreenValues.build(
        from: entries,
        matching: query,
        selectedAddress: open,
        isLoading: isLoading,
        errorMessage: entries.isEmpty ? errorMessage : nil
      ),
      query: $query,
      onSelectPage: show,
      onSubmitAddress: {
        guard let url = BrowserAddress.url(for: query) else { return }
        query = ""
        show(url.absoluteString)
      },
      onRefresh: load
    ) { page in
      SiteMarkView(
        title: page.title, address: page.address, gateway: context.place.gateway,
        project: context.project.channelId, browser: context.place.work.browser)
    }
    .task(id: context.place.store.connected) { await load() }
  }

  private var open: String? {
    if case .page(_, let address) = context.place.shown { return address }
    return nil
  }

  private func show(_ address: String) {
    context.place.open(.page(project: context.project.channelId, address: address))
  }

  private func load() async {
    guard let browser = context.place.work.browser else {
      isLoading = false
      errorMessage = WorkCopy.notOffered
      return
    }
    isLoading = entries.isEmpty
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
}
