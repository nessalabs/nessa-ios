import Foundation

/// Plain row value for one handoff in ``HandoffsScreen``.
struct HandoffRowValue: Identifiable, Sendable, Equatable {
  let id: String
  let title: String
  let person: String
  let stageLabel: String
  let note: String?
  let age: String?
  let isOffer: Bool
  let wish: HandoffWish?
  let isSelected: Bool

  init(
    id: String,
    title: String,
    person: String,
    stageLabel: String,
    note: String? = nil,
    age: String? = nil,
    isOffer: Bool = false,
    wish: HandoffWish? = nil,
    isSelected: Bool = false
  ) {
    self.id = id
    self.title = title
    self.person = person
    self.stageLabel = stageLabel
    self.note = note
    self.age = age
    self.isOffer = isOffer
    self.wish = wish
    self.isSelected = isSelected
  }

  static func from(
    _ handoff: Handoff,
    nowMs: Double,
    isSelected: Bool = false
  ) -> HandoffRowValue {
    let title = handoff.title?.trimmingCharacters(in: .whitespacesAndNewlines)
    let displayTitle = (title?.isEmpty == false) ? title! : "Chat from \(handoff.person)"
    return HandoffRowValue(
      id: handoff.id,
      title: displayTitle,
      person: handoff.person,
      stageLabel: Self.label(for: handoff),
      note: handoff.note,
      age: handoff.atMs.map { TodayValues.formatAge(updatedAtMs: $0, nowMs: nowMs) },
      isOffer: handoff.offered,
      wish: handoff.wish,
      isSelected: isSelected
    )
  }

  static func label(for handoff: Handoff) -> String {
    if handoff.offered { return "Waiting for your answer" }
    switch handoff.stage {
    case .asked: return "Waiting for \(handoff.person)"
    case .theirs: return "With \(handoff.person)"
    case .returning: return handoff.stuck ? "Stuck returning" : "Returning"
    case .arriving: return "Arriving"
    case .here: return "Open here"
    case .over: return "Returned"
    }
  }
}

/// Plain screen state for ``HandoffsScreen``.
struct HandoffsValues: Sendable, Equatable {
  let received: [HandoffRowValue]
  let sent: [HandoffRowValue]
  let isLoading: Bool
  let trouble: String?

  init(
    received: [HandoffRowValue] = [],
    sent: [HandoffRowValue] = [],
    isLoading: Bool = false,
    trouble: String? = nil
  ) {
    self.received = received
    self.sent = sent
    self.isLoading = isLoading
    self.trouble = trouble
  }

  var isEmpty: Bool {
    received.isEmpty && sent.isEmpty
  }
}

/// Callbacks passed from ``HandoffsCoordinator`` into ``HandoffsScreen``.
@MainActor
struct HandoffsActions {
  let openHandoff: (String) -> Void
  let refresh: () async -> Void

  init(
    openHandoff: @escaping (String) -> Void = { _ in },
    refresh: @escaping () async -> Void = {}
  ) {
    self.openHandoff = openHandoff
    self.refresh = refresh
  }
}
