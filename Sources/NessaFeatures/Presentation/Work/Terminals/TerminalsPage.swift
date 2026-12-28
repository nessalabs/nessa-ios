import NessaDesignSystem
import SwiftUI

/// The project’s terminals, running and finished.
struct TerminalsPage: View {
  let context: ProjectPageContext
  @State private var items: Loaded<[NessaTerminal]> = .loading

  var body: some View {
    LoadedView(state: items, retry: { Task { await load() } }) { items in
      if items.isEmpty {
        WorkNotice("No terminals open")
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(items) { item in
              Button { context.place.open(.terminal(item.id)) } label: {
                WorkRow(item.title, detail: item.runsOn) { NessaIcon(.terminal, size: WorkStyle.rowIcon) }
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
    guard let port = context.place.work.terminals else {
      items = .failed(WorkCopy.notOffered)
      return
    }
    do { items = .ready(try await port.terminals()) } catch {
      if !Task.isCancelled { items = .failed(WorkCopy.reason(error)) }
    }
  }
}
