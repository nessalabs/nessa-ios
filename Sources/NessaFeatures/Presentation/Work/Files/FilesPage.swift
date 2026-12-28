import NessaDesignSystem
import SwiftUI

/// A project’s files: its folders as a tree, a search over names and text, and the branch.
struct FilesPage: View {
  let context: ProjectPageContext
  @State private var items: Loaded<[ProjectFile]> = .loading

  var body: some View {
    LoadedView(state: items, retry: { Task { await load() } }) { items in
      if items.isEmpty {
        WorkNotice("No files here")
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(items) { item in
              Button { context.place.open(.file(project: context.project.channelId, path: item.path)) } label: {
                WorkRow(item.name) { NessaIcon(item.kind == .folder ? .folder : .file, size: WorkStyle.rowIcon) }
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
    guard let port = context.place.work.files else {
      items = .failed(WorkCopy.notOffered)
      return
    }
    do { items = .ready(try await port.files(in: context.project.channelId, at: "", after: nil).items) } catch {
      if !Task.isCancelled { items = .failed(WorkCopy.reason(error)) }
    }
  }
}
