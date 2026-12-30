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

/// Plain screen state for ``HandoffDetailScreen``.
struct HandoffDetailValues: Sendable, Equatable {
  let id: String
  let title: String
  let person: String
  let directionLabel: String
  let stageLabel: String
  let note: String?
  let sizeLabel: String?
  let age: String?
  let canAcceptOrDecline: Bool
  let wish: HandoffWish?
  let isBusy: Bool
  let statusMessage: String?

  init(
    id: String,
    title: String,
    person: String,
    directionLabel: String,
    stageLabel: String,
    note: String? = nil,
    sizeLabel: String? = nil,
    age: String? = nil,
    canAcceptOrDecline: Bool = false,
    wish: HandoffWish? = nil,
    isBusy: Bool = false,
    statusMessage: String? = nil
  ) {
    self.id = id
    self.title = title
    self.person = person
    self.directionLabel = directionLabel
    self.stageLabel = stageLabel
    self.note = note
    self.sizeLabel = sizeLabel
    self.age = age
    self.canAcceptOrDecline = canAcceptOrDecline
    self.wish = wish
    self.isBusy = isBusy
    self.statusMessage = statusMessage
  }

  var primaryActionTitle: String? {
    if canAcceptOrDecline { return "Accept" }
    guard let wish else { return nil }
    switch wish {
    case .cancel: return "Cancel handoff"
    case .takeBack: return "Take back"
    case .handBack: return "Hand back"
    }
  }

  var secondaryActionTitle: String? {
    canAcceptOrDecline ? "Decline" : nil
  }

  static func from(
    _ handoff: Handoff,
    nowMs: Double,
    isBusy: Bool = false,
    statusMessage: String? = nil
  ) -> HandoffDetailValues {
    let title = handoff.title?.trimmingCharacters(in: .whitespacesAndNewlines)
    let displayTitle = (title?.isEmpty == false) ? title! : "Handoff"
    return HandoffDetailValues(
      id: handoff.id,
      title: displayTitle,
      person: handoff.person,
      directionLabel: handoff.side == .received ? "From" : "To",
      stageLabel: HandoffRowValue.label(for: handoff),
      note: handoff.note,
      sizeLabel: FilesValues.formatSize(handoff.bytes),
      age: handoff.atMs.map { TodayValues.formatAge(updatedAtMs: $0, nowMs: nowMs) },
      canAcceptOrDecline: handoff.offered,
      wish: handoff.wish,
      isBusy: isBusy,
      statusMessage: statusMessage
    )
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

/// Callbacks passed from ``HandoffDetailCoordinator`` into ``HandoffDetailScreen``.
@MainActor
struct HandoffDetailActions {
  let back: (() -> Void)?
  let accept: () -> Void
  let decline: () -> Void
  let performWish: (HandoffWish) -> Void

  init(
    back: (() -> Void)? = nil,
    accept: @escaping () -> Void = {},
    decline: @escaping () -> Void = {},
    performWish: @escaping (HandoffWish) -> Void = { _ in }
  ) {
    self.back = back
    self.accept = accept
    self.decline = decline
    self.performWish = performWish
  }
}
