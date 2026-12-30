import NessaDesignSystem
import SwiftUI

/// Steps through the queue one decision doc at a time. Answering slides the next
/// waiting decision in from the trailing edge; answering the last one goes back.
struct DecisionPager: View {
  var gateways: GatewaysViewModel
  /// The decision in view, each time it moves on.
  let onShow: (GatewayItemID) -> Void
  /// Nothing waits any more.
  let onDone: () -> Void
  /// Words in a question lead to a chat on the question's gateway.
  let onFollow: (ChatAddress, GatewayID) -> Void
  let onOpenThread: (GatewayItemID) -> Void
  @State private var current: GatewayItemID
  /// The review the gateway took from here in each chat, kept out of the queue until the store
  /// drops it.
  @State private var answered: [GatewayItemID: String] = [:]
  /// The decision being answered, shown until the pager moves on though the store has already
  /// dropped it.
  @State private var answering: (id: GatewayItemID, permission: NessaPermission)?
  @State private var takenCount = 0
  /// Nothing was left to move on to. Beside Today the pager stays, and shows what its chat asks
  /// next.
  @State private var isDone = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(
    gateways: GatewaysViewModel, startID: GatewayItemID,
    onShow: @escaping (GatewayItemID) -> Void, onDone: @escaping () -> Void,
    onFollow: @escaping (ChatAddress, GatewayID) -> Void,
    onOpenThread: @escaping (GatewayItemID) -> Void
  ) {
    self.gateways = gateways
    self.onShow = onShow
    self.onDone = onDone
    self.onFollow = onFollow
    self.onOpenThread = onOpenThread
    _current = State(initialValue: startID)
  }

  /// The decision after `current` in the list as it stands once `current` is gone.
  static func next<ID: Equatable>(after current: ID, in list: [ID]) -> ID? {
    guard let index = list.firstIndex(of: current) else { return list.first }
    let remaining = list.filter { $0 != current }
    guard !remaining.isEmpty else { return nil }
    return index < remaining.count ? remaining[index] : remaining.first
  }

  /// Whether a chat waits only for the review taken from it, or for one not read yet.
  static func isAnswered(review: String?, taken: String?) -> Bool {
    guard let taken else { return false }
    return review == nil || review == taken
  }

  private func shown(_ id: GatewayItemID, waiting: NessaPermission?) -> NessaPermission? {
    guard let answering, answering.id == id else { return waiting }
    if isDone, let waiting, waiting.review != answering.permission.review { return waiting }
    return answering.permission
  }

  private var queue: [GatewayItemID] {
    gateways.agentsGlance.ids(.needsYou).filter { itemID in
      let review = gateways.store(for: itemID.gateway)?.waitingPermission(in: itemID.raw)?.review
      return !Self.isAnswered(review: review, taken: answered[itemID])
    }
  }

  var body: some View {
    let queue = queue
    ZStack {
      page(current, queue: queue)
        .leadsToChats(of: gateways.store(for: current.gateway)) { onFollow($0, current.gateway) }
        .id(current)
        .transition(NessaMotion.stepOn)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .messagesAmbientGround()
    .sensoryFeedback(.success, trigger: takenCount)
    .onChange(of: current, initial: true) { _, current in onShow(current) }
  }

  @ViewBuilder private func page(_ id: GatewayItemID, queue: [GatewayItemID]) -> some View {
    if let owner = gateways.store(for: id.gateway) {
      if let permission = shown(id, waiting: owner.waitingPermission(in: id.raw)) {
        DecisionDetailView(
          permission: permission,
          source: owner.decisionSource(for: id.raw),
          background: owner.decisionBackground(for: id.raw),
          queuePosition: queue.firstIndex(of: id).map { ($0 + 1, queue.count) },
          onOpenThread: { onOpenThread(id) },
          onAnswer: { option in
            let before = queue
            answering = (id, permission)
            isDone = false
            let answer = await owner.answer(permission, option: option, in: id.raw)
            guard answer == .taken else {
              answering = nil
              return answer
            }
            takenCount += 1
            answered[id] = permission.review
            let waiting = Set(self.queue)
            // Its place in the list it was answered in says which comes next.
            if let next = Self.next(after: id, in: before.filter { $0 == id || waiting.contains($0) })
              ?? self.queue.first
            {
              withAnimation(reduceMotion ? nil : NessaMotion.step) {
                current = next
                answering = nil
              }
            } else {
              isDone = true
              onDone()
            }
            return answer
          }
        )
        // Another question in the same chat is another page, with nothing picked yet.
        .id(permission.review)
      } else {
        ScrollView { emptyState }
          .padding(.horizontal, MessagesStyle.horizontal)
          .screenBar("Decisions")
      }
    } else {
      DisconnectedGatewayView()
    }
  }

  private var emptyState: some View {
    VStack(spacing: NessaSpacing.sm) {
      Image(systemName: "checkmark.circle")
        .font(PairingStyle.stageIconFont)
        .foregroundStyle(MessagesStyle.secondary)
      Text("All caught up")
        .font(MessagesStyle.title)
        .foregroundStyle(MessagesStyle.foreground)
      Text("When an agent needs your input or approval, its context and options will appear here.")
        .font(MessagesStyle.body)
        .foregroundStyle(MessagesStyle.secondary)
        .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity)
    .padding(PairingStyle.stageCardPadding)
    .nessaCard()
    .padding(.top, NessaSpacing.md)
  }
}
