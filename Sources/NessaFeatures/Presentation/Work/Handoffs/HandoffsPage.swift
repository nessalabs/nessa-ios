import NessaDesignSystem
import SwiftUI

/// Chats handed to this person, and this project's chats handed to others.
struct HandoffsPage: View {
  let context: ProjectPageContext
  @State private var model = HandoffsModel()

  /// What the list is followed anew for.
  private struct Cause: Hashable {
    let active: Bool
    let connection: Int
  }
  private var store: MessagesViewModel { context.place.store }
  private var port: (any HandoffsGateway)? { context.place.work.handoffs }

  var body: some View {
    LoadedView(state: model.list, retry: { Task { await model.read(port) } }) { list in
      let chats = Set(store.threads(in: context.project).map(\.id))
      let shown = list.shown { chats.contains($0) }
      if shown.received.isEmpty, shown.sent.isEmpty {
        WorkNotice(
          "No handoffs yet",
          detail: list.trouble.map { HandoffCopy.sentence($0, about: "") })
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            group("Received", shown.received)
            if let trouble = list.trouble {
              Text(HandoffCopy.sentence(trouble, about: ""))
                .font(WorkStyle.rowDetail)
                .foregroundStyle(WorkStyle.quietInk)
                .padding(.horizontal, WorkStyle.rowInset)
                .padding(.vertical, NessaSpacing.xs)
            }
            group("Sent", shown.sent)
          }
          .padding(.horizontal, NessaSpacing.xs)
          .padding(.bottom, NessaSpacing.xl)
        }
        .refreshable { await model.read(port) }
        .messagesScrollEdges()
      }
    }
    .task(id: Cause(active: context.active, connection: store.connectionRevision)) {
      if context.active { await model.follow(port) }
    }
  }

  @ViewBuilder private func group(_ title: String, _ handoffs: [Handoff]) -> some View {
    if !handoffs.isEmpty {
      WorkGroupTitle(title)
      ForEach(handoffs) { handoff in
        let place = ProjectPlace.handoff(handoff.id, project: context.project.channelId)
        Button { context.place.open(place) } label: {
          WorkRow(
            HandoffCopy.title(handoff, chatName: context.place.handoffName),
            detail: HandoffCopy.detail(handoff),
            trailing: handoff.atMs.map { RelativeAge.short(sinceMs: $0) },
            chosen: context.place.shown == place
          ) {
            PersonDisc(handoff.person, size: HandoffsStyle.person)
          }
        }
        .buttonStyle(.nessaPress)
      }
    }
  }
}

extension WorkContext {
  /// A chat's own title; `nil` for one that isn't listed or has none yet.
  func handoffName(_ chat: String) -> String? {
    store.conversations.first { $0.id == chat }?.title
  }
}
