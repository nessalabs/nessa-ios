import Foundation

/// Plain row value for one handoff in ``HandoffsScreen``.
struct HandoffRowValue: Identifiable, Sendable, Equatable {
  let id: String
  let title: String
  let person: String
  let detail: String
  var age: String?
  var isSelected = false

  static func from(
    _ handoff: Handoff, title: String, nowMs: Double, isSelected: Bool = false
  ) -> HandoffRowValue {
    HandoffRowValue(
      id: handoff.id, title: title, person: handoff.person,
      detail: HandoffCopy.detail(handoff),
      age: handoff.atMs.map { TodayValues.formatAge(updatedAtMs: $0, nowMs: nowMs) },
      isSelected: isSelected)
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
