import Foundation
import NessaDesignSystem

/// Visual status of a chat row across Today, Projects, Project, and Search.
enum TodayChatState: Sendable, Equatable, Hashable {
  case working(done: Int?, total: Int?)
  case asks
  case done
  case quiet

  var progressMode: NessaProgressRing.Mode? {
    switch self {
    case .working(let done, let total):
      if let done, let total, total > 0 {
        return .steps(done: done, total: total)
      }
      return .indeterminate
    case .asks, .done, .quiet:
      return nil
    }
  }

  var badge: NessaAgentAvatar.Badge? {
    switch self {
    case .asks: .asks
    case .done: .done
    case .working, .quiet: nil
    }
  }
}

/// Plain value representing one chat row rendered by Today, Projects, Project, or Search.
struct TodayChatRowValue: Identifiable, Sendable, Equatable {
  let id: GatewayItemID
  let title: String
  let detail: String
  let age: String
  let agent: String?
  let state: TodayChatState
  let isSelected: Bool

  init(
    id: GatewayItemID,
    title: String,
    detail: String,
    age: String,
    agent: String?,
    state: TodayChatState,
    isSelected: Bool = false
  ) {
    self.id = id
    self.title = title
    self.detail = detail
    self.age = age
    self.agent = agent
    self.state = state
    self.isSelected = isSelected
  }

  var avatarStackItem: NessaAvatarStack.Item {
    NessaAvatarStack.Item(
      id: id.token,
      agent: agent
    )
  }
}

/// One answer choice on a waiting question card.
struct TodayQuestionOptionValue: Identifiable, Sendable, Equatable {
  let id: String
  let title: String
  let rationale: String?
  let isRecommended: Bool

  init(
    id: String,
    title: String,
    rationale: String? = nil,
    isRecommended: Bool = false
  ) {
    self.id = id
    self.title = title
    self.rationale = rationale
    self.isRecommended = isRecommended
  }
}

/// Plain value for one waiting question shown in Today's question deck.
struct TodayQuestionValue: Identifiable, Sendable, Equatable {
  let id: GatewayItemID
  let title: String
  let prompt: String
  let sourceLabel: String
  let agent: String?
  let options: [TodayQuestionOptionValue]

  init(
    id: GatewayItemID,
    title: String,
    prompt: String,
    sourceLabel: String,
    agent: String?,
    options: [TodayQuestionOptionValue]
  ) {
    self.id = id
    self.title = title
    self.prompt = prompt
    self.sourceLabel = sourceLabel
    self.agent = agent
    self.options = options
  }
}

/// Plain screen state for ``TodayScreen``.
struct TodayValues: Sendable, Equatable {
  static let workingInitialLimit = 5

  let questions: [TodayQuestionValue]
  let working: [TodayChatRowValue]

  init(
    questions: [TodayQuestionValue] = [],
    working: [TodayChatRowValue] = []
  ) {
    self.questions = questions
    self.working = working
  }

  /// Questions are omitted entirely when none are waiting.
  var showsQuestionsSection: Bool {
    !questions.isEmpty
  }

  var isEmpty: Bool {
    questions.isEmpty && working.isEmpty
  }

  /// Compact age string (`now`, `3m`, `2h`, `4d`) for list metadata.
  static func formatAge(updatedAtMs: Double, nowMs: Double) -> String {
    let seconds = max(0, (nowMs - updatedAtMs) / 1000)
    if seconds < 60 { return "now" }
    let minutes = Int(seconds / 60)
    if minutes < 60 { return "\(minutes)m" }
    let hours = minutes / 60
    if hours < 24 { return "\(hours)h" }
    let days = hours / 24
    return "\(days)d"
  }
}

/// Callbacks passed from ``TodayCoordinator`` into ``TodayScreen``.
@MainActor
struct TodayActions {
  let openChat: (GatewayItemID) -> Void
  let openQuestion: (GatewayItemID) -> Void
  let answerQuestion: (GatewayItemID, String) -> Void
  let openSearch: () -> Void
  /// Nil where a sidebar leads there.
  let openSettings: (() -> Void)?
  let refresh: () async -> Void

  init(
    openChat: @escaping (GatewayItemID) -> Void = { _ in },
    openQuestion: @escaping (GatewayItemID) -> Void = { _ in },
    answerQuestion: @escaping (GatewayItemID, String) -> Void = { _, _ in },
    openSearch: @escaping () -> Void = {},
    openSettings: (() -> Void)? = nil,
    refresh: @escaping () async -> Void = {}
  ) {
    self.openChat = openChat
    self.openQuestion = openQuestion
    self.answerQuestion = answerQuestion
    self.openSearch = openSearch
    self.openSettings = openSettings
    self.refresh = refresh
  }
}
