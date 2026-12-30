import Foundation

/// One selectable answer choice on ``QuestionsScreen``.
public struct QuestionChoiceValue: Identifiable, Equatable, Sendable {
  public let id: String
  public let title: String
  public let rationale: String?
  public let isRecommended: Bool

  public init(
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

/// Plain values rendered by ``QuestionsScreen``.
public struct QuestionScreenValues: Equatable, Sendable {
  public let chatTitle: String
  public let projectName: String?
  public let agentName: String?
  public let ageText: String?
  public let question: String
  public let summary: String?
  public let background: String?
  public let recommendedReason: String?
  public let choices: [QuestionChoiceValue]
  public let isSending: Bool
  public let errorMessage: String?

  public init(
    chatTitle: String,
    projectName: String? = nil,
    agentName: String? = nil,
    ageText: String? = nil,
    question: String,
    summary: String? = nil,
    background: String? = nil,
    recommendedReason: String? = nil,
    choices: [QuestionChoiceValue],
    isSending: Bool = false,
    errorMessage: String? = nil
  ) {
    self.chatTitle = chatTitle
    self.projectName = projectName
    self.agentName = agentName
    self.ageText = ageText
    self.question = question
    self.summary = summary
    self.background = background
    self.recommendedReason = recommendedReason
    self.choices = choices
    self.isSending = isSending
    self.errorMessage = errorMessage
  }

  public var metaLine: String? {
    let parts = [projectName, agentName, ageText].compactMap { value -> String? in
      guard let value, !value.isEmpty else { return nil }
      return value
    }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }
}

/// Pure gating state ensuring nothing is sent until a choice is selected and
/// "Send answer" is explicitly tapped.
public struct QuestionSubmissionState: Equatable, Sendable {
  public var selectedChoiceID: String?
  public var isSending: Bool

  public init(selectedChoiceID: String? = nil, isSending: Bool = false) {
    self.selectedChoiceID = selectedChoiceID
    self.isSending = isSending
  }

  /// True only when a choice is selected and no submission is already in flight.
  public var canSend: Bool {
    selectedChoiceID != nil && !isSending
  }

  public mutating func select(_ choiceID: String) {
    guard !isSending else { return }
    selectedChoiceID = choiceID
  }

  /// Resolves the choice that would be sent when "Send answer" is tapped.
  public func pendingChoice(in choices: [QuestionChoiceValue]) -> QuestionChoiceValue? {
    guard canSend, let selectedChoiceID else { return nil }
    return choices.first { $0.id == selectedChoiceID }
  }
}
