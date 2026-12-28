import NessaDesignSystem
import SwiftUI

/// A project page that is one list: read while the page is shown, one row for each item, and a
/// tap opens its place.
struct WorkList<Item: Identifiable & Sendable, Row: View>: View {
  let context: ProjectPageContext
  let empty: String
  let load: () async throws -> [Item]
  let place: (Item) -> ProjectPlace
  @ViewBuilder let row: (Item) -> Row
  @State private var items: Loaded<[Item]> = .loading

  var body: some View {
    LoadedView(state: items, retry: { Task { await read() } }) { items in
      if items.isEmpty {
        WorkNotice(empty)
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(items) { item in
              Button { context.place.open(place(item)) } label: { row(item) }
                .buttonStyle(.nessaPress)
            }
          }
          .padding(.horizontal, NessaSpacing.xs)
        }
        .messagesScrollEdges()
      }
    }
    .task(id: context.active) { if context.active { await read() } }
  }

  private func read() async {
    do { items = .ready(try await load()) } catch {
      if !Task.isCancelled { items = .failed(WorkCopy.reason(error)) }
    }
  }
}
