import Foundation

/// Structured representation of a Nessa decision (`ask_owner`), matching
/// nessa-agent's `OwnerAsk` and `OwnerAskChoice` schema while staying
/// backwards-compatible with plain `NessaPermission` tool reviews.
public struct NessaDecision: Equatable, Sendable {
  public struct Choice: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let consequence: String?
    public let undo: Undo?
    public let effort: Effort?
    public let pros: [String]
    public let cons: [String]
    public let option: NessaPermission.Option

    public enum Undo: String, Codable, Equatable, Sendable {
      case easy, costly, no
      public var label: String {
        switch self {
        case .easy: return "Easy to undo"
        case .costly: return "Costly to undo"
        case .no: return "Irreversible"
        }
      }
    }

    public enum Effort: String, Codable, Equatable, Sendable {
      case small, medium, large
      public var label: String {
        switch self {
        case .small: return "Small effort"
        case .medium: return "Medium effort"
        case .large: return "Large effort"
        }
      }
    }
  }

  public let question: String
  public let summary: String?
  public let background: String?
  public let steps: [String]
  public let recommendedIndex: Int?
  public let reason: String?
  public let choices: [Choice]
  public let toolName: String
  public let commandOrSpec: String?
  /// What the agent may do from then on, once the person approves it.
  public var grants: [String] = []

  /// One question the person answers, with its own choices. A tabbed form shows each under
  /// its short `header`.
  public struct Question: Identifiable, Equatable, Sendable {
    public let id: String
    /// The tab's label; nil falls back to the question's place in the form.
    public let header: String?
    public let prompt: String
    public let choices: [Choice]
    public let recommendedIndex: Int?

    public init(
      id: String, header: String? = nil, prompt: String, choices: [Choice],
      recommendedIndex: Int? = nil
    ) {
      self.id = id
      self.header = header
      self.prompt = prompt
      self.choices = choices
      self.recommendedIndex = recommendedIndex
    }
  }

  /// The questions the decision asks. The wire's `OwnerAsk` (and a plain permission review)
  /// carries exactly one question, answered by one option, so this is always one today; the
  /// form over it is written for any number.
  public var questions: [Question] {
    [
      Question(
        id: "question", prompt: question, choices: choices, recommendedIndex: recommendedIndex)
    ]
  }

  public var recommendedChoice: Choice? {
    guard let recommendedIndex, choices.indices.contains(recommendedIndex) else { return nil }
    return choices[recommendedIndex]
  }

  /// The answer that may be gone with unpicked. What an answer lets the agent do from then on
  /// is given by the person, never by default.
  public var suggestedChoice: Choice? { grants.isEmpty ? recommendedChoice : nil }

  /// Parses an `OwnerAsk`-shaped JSON payload when present inside
  /// `permission.argumentsJson`, otherwise adapts a plain `NessaPermission`.
  public static func from(permission: NessaPermission, fallbackBackground: String?) -> NessaDecision {
    if let data = permission.argumentsJson.data(using: .utf8),
      let ask = try? JSONDecoder().decode(OwnerAskPayload.self, from: data)
    {
      let choices: [Choice] = permission.options.enumerated().map { index, option in
        let meta = ask.choices?.indices.contains(index) == true ? ask.choices?[index] : nil
        return Choice(
          id: option.id,
          label: meta?.label ?? option.label,
          consequence: meta?.consequence,
          undo: meta?.undo,
          effort: meta?.effort,
          pros: meta?.pros ?? [],
          cons: meta?.cons ?? [],
          option: option
        )
      }
      return NessaDecision(
        question: ask.question ?? permission.headline,
        summary: ask.summary,
        background: ask.background ?? fallbackBackground,
        steps: ask.steps ?? [],
        recommendedIndex: ask.recommended,
        reason: ask.reason,
        choices: choices,
        toolName: permission.toolName,
        commandOrSpec: ask.command,
        grants: ask.access?.grants ?? []
      )
    }

    let choices = permission.options.map { option in
      Choice(
        id: option.id,
        label: option.label,
        consequence: nil,
        undo: nil,
        effort: nil,
        pros: [],
        cons: [],
        option: option
      )
    }
    let trimmedSpec = permission.argumentsJson.trimmingCharacters(in: .whitespacesAndNewlines)
    return NessaDecision(
      question: permission.headline,
      summary: nil,
      background: fallbackBackground,
      steps: [],
      // Nobody recommends one here: leave to run a tool is only asked for.
      recommendedIndex: nil,
      reason: nil,
      choices: choices,
      toolName: permission.toolName,
      commandOrSpec: trimmedSpec.isEmpty ? nil : trimmedSpec
    )
  }
}

private struct OwnerAskPayload: Decodable {
  struct ChoicePayload: Decodable {
    let label: String?
    let consequence: String?
    let undo: NessaDecision.Choice.Undo?
    let effort: NessaDecision.Choice.Effort?
    let pros: [String]?
    let cons: [String]?
  }

  let question: String?
  let summary: String?
  let background: String?
  let steps: [String]?
  let recommended: Int?
  let reason: String?
  let choices: [ChoicePayload]?
  let command: String?
  let access: OwnerAsk.Access?
}
