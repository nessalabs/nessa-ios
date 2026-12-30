import Foundation

/// One searchable chat row across projects and computers.
struct SearchChatItem: Identifiable, Sendable, Equatable {
  let id: GatewayItemID
  let title: String
  let preview: String
  let projectName: String?
  let computerLabel: String?
  let age: String
  let agent: String?
  let state: TodayChatState

  init(
    id: GatewayItemID,
    title: String,
    preview: String,
    projectName: String? = nil,
    computerLabel: String? = nil,
    age: String,
    agent: String? = nil,
    state: TodayChatState = .quiet
  ) {
    self.id = id
    self.title = title
    self.preview = preview
    self.projectName = projectName
    self.computerLabel = computerLabel
    self.age = age
    self.agent = agent
    self.state = state
  }

  var detailLine: String {
    let parts = [projectName, computerLabel, preview]
      .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    return parts.joined(separator: " · ")
  }
}

/// Plain screen state for ``SearchScreen``.
struct SearchValues: Sendable, Equatable {
  let query: String
  let results: [SearchChatItem]

  init(query: String = "", results: [SearchChatItem] = []) {
    self.query = query
    self.results = results
  }

  /// Pure case-insensitive filter across title, preview, project, computer, and agent.
  static func filter(_ items: [SearchChatItem], query: String) -> [SearchChatItem] {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return items }
    let needle = trimmed.lowercased()
    return items.filter { item in
      item.title.lowercased().contains(needle)
        || item.preview.lowercased().contains(needle)
        || (item.projectName?.lowercased().contains(needle) ?? false)
        || (item.computerLabel?.lowercased().contains(needle) ?? false)
        || (item.agent?.lowercased().contains(needle) ?? false)
    }
  }
}

/// Callbacks passed from ``SearchCoordinator`` into ``SearchScreen``.
@MainActor
struct SearchActions {
  let openChat: (GatewayItemID) -> Void
  let close: () -> Void

  init(
    openChat: @escaping (GatewayItemID) -> Void = { _ in },
    close: @escaping () -> Void = {}
  ) {
    self.openChat = openChat
    self.close = close
  }
}
