import NessaDesignSystem
import SwiftUI

/// What a project’s chats made.
struct ArtifactsPage: View {
  let context: ProjectPageContext
  @State private var items: Loaded<[LibraryArtifact]> = .loading

  var body: some View {
    LoadedView(state: items, retry: { Task { await load() } }) { items in
      if items.isEmpty {
        WorkNotice("No artifacts yet")
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(items) { item in
              Button { context.place.open(.artifact(item.id)) } label: {
                WorkRow(item.title, detail: item.chatTitle) { NessaIcon(.artifact, size: WorkStyle.rowIcon) }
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
    guard let port = context.place.work.artifacts else {
      items = .failed(WorkCopy.notOffered)
      return
    }
    do { items = .ready(try await port.artifacts(in: context.project.channelId, kind: nil, sort: .newest, after: nil).items) } catch {
      if !Task.isCancelled { items = .failed(WorkCopy.reason(error)) }
    }
  }
}
