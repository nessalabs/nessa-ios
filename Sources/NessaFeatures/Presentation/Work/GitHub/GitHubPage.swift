import NessaDesignSystem
import SwiftUI

/// A project’s pull requests and issues.
struct GitHubPage: View {
  let context: ProjectPageContext
  @State private var items: Loaded<[GitHubPull]> = .loading

  var body: some View {
    LoadedView(state: items, retry: { Task { await load() } }) { items in
      if items.isEmpty {
        WorkNotice("Nothing open on GitHub")
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(items) { item in
              Button { context.place.open(.pull(item.item)) } label: {
                WorkRow(item.title, detail: "#\(item.item.number), \(item.branch)") { NessaIcon(.pull, size: WorkStyle.rowIcon) }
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
    guard let port = context.place.work.github else {
      items = .failed(WorkCopy.notOffered)
      return
    }
    do { items = .ready(try await port.feed(of: context.project.channelId).pulls) } catch {
      if !Task.isCancelled { items = .failed(WorkCopy.reason(error)) }
    }
  }
}
