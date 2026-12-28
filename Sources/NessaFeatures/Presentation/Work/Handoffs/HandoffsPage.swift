import NessaDesignSystem
import SwiftUI

/// Chats handed to this person, and by them.
struct HandoffsPage: View {
  let context: ProjectPageContext
  @State private var items: Loaded<[Handoff]> = .loading

  var body: some View {
    LoadedView(state: items, retry: { Task { await load() } }) { items in
      if items.isEmpty {
        WorkNotice("No handoffs yet")
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(items) { item in
              Button { context.place.open(.handoff(item.id)) } label: {
                WorkRow(item.title, detail: item.person) { NessaIcon(.handoff, size: WorkStyle.rowIcon) }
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
    guard let port = context.place.work.handoffs else {
      items = .failed(WorkCopy.notOffered)
      return
    }
    do { items = .ready(try await port.handoffs()) } catch {
      if !Task.isCancelled { items = .failed(WorkCopy.reason(error)) }
    }
  }
}
