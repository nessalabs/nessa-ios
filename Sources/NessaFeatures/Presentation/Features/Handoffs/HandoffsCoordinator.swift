import SwiftUI

/// Chats handed to this person, and this project's chats handed to others, followed while they
/// are on screen.
struct HandoffsCoordinator: View {
  let context: ProjectPageContext

  @State private var model = HandoffsModel()

  private var store: MessagesViewModel { context.place.store }
  private var port: (any HandoffsGateway)? { context.place.work.handoffs }

  var body: some View {
    TimelineView(.everyMinute) { time in
      HandoffsScreen(
        values: values(nowMs: time.date.timeIntervalSince1970 * 1000),
        actions: HandoffsActions(
          openHandoff: {
            context.place.open(.handoff($0, project: context.project.channelId))
          },
          refresh: { await model.read(port) }))
    }
    .task(id: store.connectionRevision) { await model.follow(port) }
  }

  private func values(nowMs: Double) -> HandoffsValues {
    let list: HandoffList
    switch model.list {
    case .loading: return HandoffsValues(isLoading: true)
    case .failed(let reason): return HandoffsValues(trouble: reason)
    case .ready(let read): list = read
    }
    var open: String?
    if case .handoff(let id, _) = context.place.shown { open = id }
    let chats = Set(store.threads(in: context.project).map(\.id))
    let shown = list.shown { chats.contains($0) }
    func rows(_ handoffs: [Handoff]) -> [HandoffRowValue] {
      handoffs.map {
        HandoffRowValue.from(
          $0, title: context.place.title($0), nowMs: nowMs, isSelected: $0.id == open)
      }
    }
    return HandoffsValues(
      received: rows(shown.received), sent: rows(shown.sent),
      trouble: list.trouble.map { HandoffCopy.sentence($0, about: "") })
  }
}

extension WorkContext {
  func title(_ handoff: Handoff) -> String {
    HandoffCopy.title(
      handoff,
      chatName: store.conversations.first { $0.id == handoff.chat }?.title)
  }
}
