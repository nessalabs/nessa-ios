import Foundation
import NessaWorkCard
import Observation

/// Whether the phone shows the card, which takes room beside its clock.
@MainActor @Observable final class WorkCardPresence {
  fileprivate(set) var up = false
}

/// Keeps the Lock Screen's card of working chats. While the app is open nobody sees it, so it
/// only lists them; once the app left the screen it follows what each one does.
@MainActor final class WorkCardModel {
  struct Chat {
    let id: GatewayItemID
    let store: MessagesViewModel
    let title: String
    var waiting: Bool
  }
  private struct Entry {
    var row: WorkCard.Row
    let store: MessagesViewModel
    var over: Bool { row.state == .finished || row.state == .failed }
  }
  let presence = WorkCardPresence()
  private let showing: any WorkCardShowing
  private let changes: (MessagesViewModel) -> (any ChangesGateway)?
  private let pace: Pace
  /// In the order they began.
  private var order: [GatewayItemID] = []
  private var entries: [GatewayItemID: Entry] = [:]
  private var active = true
  private var following: Task<Void, Never>?
  private var reading = 0
  /// The card the phone draws now.
  private var said: WorkCard?

  struct Pace {
    /// Between two looks at what the chats do, once the app left the screen.
    var look = Duration.seconds(5)
    /// How long a card is taken at its word; longer than the app listens once it left the screen.
    var holds: TimeInterval = 60
  }

  init(
    showing: any WorkCardShowing, changes: @escaping (MessagesViewModel) -> (any ChangesGateway)?,
    pace: Pace = Pace()
  ) {
    self.showing = showing
    self.changes = changes
    self.pace = pace
  }

  func lists(_ id: GatewayItemID) -> Bool { entries[id] != nil }
  /// Something still being read for the card.
  var busy: Bool { reading > 0 }

  /// The chats at work on the computers the phone hears from.
  func follow(_ chats: [Chat], at gateways: Set<GatewayID>) {
    let now = Dictionary(chats.map { ($0.id, $0) }) { first, _ in first }
    var changed = false
    for (id, entry) in entries where !entry.over && now[id] == nil {
      // Out of reach while away, a computer's chats go on without the phone knowing.
      guard active || gateways.contains(id.gateway) else { continue }
      changed = true
      if active { remove(id) } else { finish(id) }
    }
    for chat in chats {
      let state: WorkCard.Row.State = chat.waiting ? .waiting : .working
      if var entry = entries[chat.id] {
        guard entry.row.state != state || entry.row.title != chat.title else { continue }
        let wasOver = entry.over
        entry.row.state = state
        entry.row.title = chat.title
        entry.row.words = Self.words(state)
        if wasOver {
          entry.row.since = .now
          entry.row.additions = 0
          entry.row.deletions = 0
        }
        entries[chat.id] = entry
      } else {
        order.append(chat.id)
        entries[chat.id] = Entry(
          row: WorkCard.Row(
            gateway: chat.id.gateway.rawValue, chat: chat.id.raw,
            agent: chat.store.views[chat.id.raw]?.runtime?.agent, title: chat.title, state: state,
            words: Self.words(state), since: .now), store: chat.store)
      }
      changed = true
      read(chat.id)
    }
    if changed { show() }
  }
  private static func words(_ state: WorkCard.Row.State) -> String {
    state == .waiting ? "Waits for your answer" : "Working"
  }

  /// Follows the chats closely while the app is away.
  func left() {
    active = false
    following?.cancel()
    following = Task { [weak self, pace] in
      while !Task.isCancelled {
        guard let self else { return }
        for (id, entry) in entries where !entry.over { read(id) }
        try? await Task.sleep(for: pace.look)
      }
    }
    // Said again even when nothing changed, or it would soon count as old.
    show(again: true)
  }

  /// The phone stops hearing about the chats: the card says so, or how they all went.
  func rest() async {
    following?.cancel()
    following = nil
    if !entries.isEmpty {
      if entries.values.allSatisfy(\.over) {
        showing.end(leaving: card)
        clear()
        notePresence()
      } else {
        show(again: true)
      }
    }
    await showing.settled()
  }

  func entered() {
    active = true
    following?.cancel()
    following = nil
    for (id, entry) in entries where entry.over { remove(id) }
    show()
  }

  /// Tells of a chat on the card itself, so the Lock Screen doesn't say it twice; false where
  /// the card isn't there to do it.
  func ring(_ alert: WorkAlert) -> Bool {
    guard !active, showing.shown, let chat = alert.chat,
      entries[GatewayItemID(gateway: alert.gateway, raw: chat)]?.row.state == .finished
    else { return false }
    said = card
    showing.show(card, until: valid, ringing: (alert.title, alert.detail))
    return true
  }

  // MARK: Reading

  private func read(_ id: GatewayItemID) {
    guard let store = entries[id]?.store else { return }
    reading += 1
    Task {
      defer { reading -= 1 }
      guard let view = try? await store.service.read(id.raw), var entry = entries[id], !entry.over
      else { return }
      let before = entry.row
      entry.row.take(view)
      guard entry.row != before else { return }
      entries[id] = entry
      show()
    }
  }

  private func finish(_ id: GatewayItemID) {
    guard let store = entries[id]?.store else { return }
    entries[id]?.row.state = .finished
    entries[id]?.row.words = "Finished"
    entries[id]?.row.since = nil
    reading += 1
    Task {
      defer { reading -= 1 }
      let view = try? await store.service.read(id.raw)
      guard entries[id]?.over == true else { return }
      guard entries[id]?.row.end(view) == true else {
        remove(id)
        return show()
      }
      show()
      guard let list = try? await changes(store)?.changes(in: id.raw), entries[id]?.over == true
      else { return }
      entries[id]?.row.take(list)
      show()
    }
  }

  // MARK: Showing

  private var card: WorkCard { WorkCard(order.compactMap { entries[$0]?.row }) }
  /// Until when the card holds; no longer than now once the phone stopped listening.
  private var valid: Date {
    active || following != nil ? .now.addingTimeInterval(pace.holds) : .now
  }

  /// The phone draws the whole card anew each time, which the person sees as a flash, so it
  /// hears only of changes, or `again` when how long the card holds is what changed.
  private func show(again: Bool = false) {
    guard !entries.isEmpty else {
      said = nil
      showing.end(leaving: nil)
      return notePresence()
    }
    let card = card
    guard again || card != said else { return }
    said = card
    showing.show(card, until: valid, ringing: nil)
    notePresence()
  }
  private func notePresence() {
    if presence.up != showing.shown { presence.up = showing.shown }
  }
  private func remove(_ id: GatewayItemID) {
    entries[id] = nil
    order.removeAll { $0 == id }
  }
  private func clear() {
    entries = [:]
    order = []
    said = nil
  }
}
