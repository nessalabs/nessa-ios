import Foundation
import NessaDesignSystem

/// Visual status of a chat row across Today, Projects, Project, and Search.
enum TodayChatState: Sendable, Equatable, Hashable {
  case working(done: Int?, total: Int?)
  case asks
  /// It answered, and that wasn't looked at yet.
  case done
  case quiet

  /// What its row says: a waiting question first, then its work, then an unread reply.
  static func of(asks: Bool, working: Bool, unread: Bool) -> TodayChatState {
    if asks { return .asks }
    if working { return .working(done: nil, total: nil) }
    return unread ? .done : .quiet
  }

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
  /// The chat it waits in.
  let id: GatewayItemID
  /// The review it is; nil where the agent asks in the chat itself, which is answered there.
  let review: String?
  let title: String
  let prompt: String
  let sourceLabel: String
  let agent: String?
  /// Exactly what a yes would let the agent do.
  let request: ApprovalRequest?
  /// What the agent may do from then on, read before it is given.
  let grants: [String]
  let options: [TodayQuestionOptionValue]

  init(
    id: GatewayItemID,
    review: String? = nil,
    title: String,
    prompt: String,
    sourceLabel: String,
    agent: String?,
    request: ApprovalRequest? = nil,
    grants: [String] = [],
    options: [TodayQuestionOptionValue]
  ) {
    self.id = id
    self.review = review
    self.request = request
    self.grants = grants
    self.title = title
    self.prompt = prompt
    self.sourceLabel = sourceLabel
    self.agent = agent
    self.options = options
  }

  /// The answer that may be gone with unpicked: never where one lets the agent do more from then
  /// on.
  var suggestedOptionID: String? {
    grants.isEmpty ? options.first(where: \.isRecommended)?.id : nil
  }

  /// Names this very question: the next one in the same chat has another key.
  var key: String { [id.token, review ?? ""].joined(separator: "|") }

  init(_ decision: GatewaysViewModel.MergedDecision, agent: String?) {
    let source = decision.source
    let place = [source.projectName, decision.computerLabel].compactMap { $0 }
      .filter { !$0.isEmpty }
    guard let permission = decision.permission else {
      self.init(
        id: decision.id, title: source.chatName, prompt: source.preview ?? "",
        sourceLabel: place.isEmpty ? source.agentName : place.joined(separator: " · "),
        agent: agent, options: [])
      return
    }
    let label = ([source.chatName] + place).filter { !$0.isEmpty }.joined(separator: " · ")
    if NessaDecision.asks(permission) {
      let asked = NessaDecision.from(permission: permission, fallbackBackground: nil)
      self.init(
        id: decision.id, review: permission.review, title: asked.question,
        prompt: asked.summary ?? "", sourceLabel: label, agent: agent, grants: asked.grants,
        options: asked.choices.enumerated().map { index, choice in
          TodayQuestionOptionValue(
            id: choice.option.id, title: choice.label, rationale: choice.consequence,
            isRecommended: index == asked.recommendedIndex)
        })
    } else {
      let request = ApprovalRequest(permission)
      self.init(
        id: decision.id, review: permission.review, title: request.title,
        prompt: request.detail ?? "", sourceLabel: label, agent: agent, request: request,
        options: permission.options.map { TodayQuestionOptionValue(id: $0.id, title: $0.label) })
    }
  }
}

/// Plain screen state for ``TodayScreen``.
struct TodayValues: Sendable, Equatable {
  static let workingInitialLimit = 5
  static let questionsInitialLimit = 4

  let questions: [TodayQuestionValue]
  /// A question is read and answered beside the list, which then only names each one.
  let questionsBeside: Bool
  let shownQuestionID: GatewayItemID?
  let working: [TodayChatRowValue]
  /// Chats made here wait to be taken by a computer.
  let hasUndelivered: Bool

  init(
    questions: [TodayQuestionValue] = [],
    questionsBeside: Bool = false,
    shownQuestionID: GatewayItemID? = nil,
    working: [TodayChatRowValue] = [],
    hasUndelivered: Bool = false
  ) {
    self.questionsBeside = questionsBeside
    self.shownQuestionID = shownQuestionID
    self.hasUndelivered = hasUndelivered
    self.questions = questions
    self.working = working
  }

  /// Questions are omitted entirely when none are waiting.
  var showsQuestionsSection: Bool {
    !questions.isEmpty
  }

  var isEmpty: Bool {
    questions.isEmpty && working.isEmpty && !hasUndelivered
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
  let openQuestion: (TodayQuestionValue) -> Void
  let answerQuestion: (TodayQuestionValue, String) async -> DecisionAnswer
  let openSearch: () -> Void
  /// Nil where a sidebar leads there.
  let openSettings: (() -> Void)?
  let refresh: () async -> Void

  init(
    openChat: @escaping (GatewayItemID) -> Void = { _ in },
    openQuestion: @escaping (TodayQuestionValue) -> Void = { _ in },
    answerQuestion: @escaping (TodayQuestionValue, String) async -> DecisionAnswer = { _, _ in
      .taken
    },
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
