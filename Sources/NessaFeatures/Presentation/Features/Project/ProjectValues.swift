import Foundation

/// Project chats partitioned into Coordinator, Needs you, Working, and Earlier.
struct ProjectChatGroups: Sendable, Equatable {
  static let initialGroupLimit = 5

  let coordinator: TodayChatRowValue?
  let needsYou: [TodayChatRowValue]
  let working: [TodayChatRowValue]
  let earlier: [TodayChatRowValue]

  init(
    coordinator: TodayChatRowValue? = nil,
    needsYou: [TodayChatRowValue] = [],
    working: [TodayChatRowValue] = [],
    earlier: [TodayChatRowValue] = []
  ) {
    self.coordinator = coordinator
    self.needsYou = needsYou
    self.working = working
    self.earlier = earlier
  }

  var isEmpty: Bool {
    coordinator == nil && needsYou.isEmpty && working.isEmpty && earlier.isEmpty
  }

  /// Pure grouping helper splitting project chats by state into Needs you, Working, and Earlier.
  static func build(
    coordinator: TodayChatRowValue?,
    chats: [TodayChatRowValue]
  ) -> ProjectChatGroups {
    var needsYou: [TodayChatRowValue] = []
    var working: [TodayChatRowValue] = []
    var earlier: [TodayChatRowValue] = []

    for chat in chats {
      if let coordinator, chat.id == coordinator.id {
        continue
      }
      switch chat.state {
      case .asks:
        needsYou.append(chat)
      case .working:
        working.append(chat)
      case .done, .quiet:
        earlier.append(chat)
      }
    }

    return ProjectChatGroups(
      coordinator: coordinator,
      needsYou: needsYou,
      working: working,
      earlier: earlier
    )
  }
}

/// Plain screen state for ``ProjectScreen``.
struct ProjectValues: Sendable, Equatable {
  let name: String
  var groups = ProjectChatGroups()

  /// What goes on in it, in one quiet line; nil while nothing does.
  var detail: String? {
    let asks = groups.needsYou.count
    let parts = [
      groups.working.isEmpty ? nil : "\(groups.working.count) working",
      asks == 0 ? nil : asks == 1 ? "1 question" : "\(asks) questions",
    ].compactMap(\.self)
    return parts.isEmpty ? nil : parts.joined(separator: ", ")
  }
}

/// Callbacks passed from ``ProjectCoordinator`` into ``ProjectScreen``.
@MainActor
struct ProjectActions {
  var openChat: (GatewayItemID) -> Void = { _ in }
  var openCoordinator: () -> Void = {}
  var newChat: () -> Void = {}
  var refresh: () async -> Void = {}
}
