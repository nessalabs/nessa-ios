import NessaDesignSystem
import SwiftUI

/// Pages open and visited on the computer.
struct BrowserPage: View {
  let context: ProjectPageContext
  @State private var items: Loaded<[BrowserPageEntry]> = .loading

  var body: some View {
    LoadedView(state: items, retry: { Task { await load() } }) { items in
      if items.isEmpty {
        WorkNotice("No pages yet")
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(items) { item in
              Button { context.place.open(.page(project: context.project.channelId, address: item.address)) } label: {
                WorkRow(item.title, detail: item.address) { NessaIcon(.site, size: WorkStyle.rowIcon) }
              }
              .buttonStyle(.nessaPress)
            }
          }
          .padding(.horizontal, NessaSpacing.xs)
        }
        .messagesScrollEdges()
      }
    }
    .task(id: context.active) { if context.active { await load() } }
  }

  private func load() async {
    guard let port = context.place.work.browser else {
      items = .failed(WorkCopy.notOffered)
      return
    }
    do { items = .ready(try await port.pages(of: context.project.channelId)) } catch {
      if !Task.isCancelled { items = .failed(WorkCopy.reason(error)) }
    }
  }
}
