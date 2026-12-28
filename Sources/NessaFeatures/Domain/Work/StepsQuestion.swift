import Foundation

/// One question waiting in a chat, as its view lists it: by key, with the start of its words.
public struct NessaQuestionEntry: Codable, Sendable, Equatable {
  public let question: String
  public let message: String
  private enum CodingKeys: String, CodingKey { case question = "questionSetId", message }
  public init(question: String, message: String) {
    self.question = question
    self.message = message
  }
}

/// What an agent waits to hear, with all it asks. Answering allows nothing; the agent only goes on
/// once it knows.
public struct NessaQuestion: Codable, Identifiable, Sendable, Equatable {
  public var id: String { question }
  /// The key the view lists it under; an answer names it.
  public let question: String
  public let executionId: String
  public let questionId: String
  /// Why the agent asks, in its own words.
  public let message: String
  public let asks: [Ask]
  private enum CodingKeys: String, CodingKey {
    case question = "questionSetId", executionId = "turnId", questionId, message
    case asks = "questions"
  }
  public init(
    question: String, executionId: String, questionId: String, message: String, asks: [Ask]
  ) {
    self.question = question
    self.executionId = executionId
    self.questionId = questionId
    self.message = message
    self.asks = asks
  }

  public struct Ask: Codable, Identifiable, Sendable, Equatable {
    public var id: String { key }
    public let key: String
    public let prompt: String
    public let header: String?
    public let multiSelect: Bool
    /// An answer in the person's own words is taken.
    public let freeText: Bool
    /// An option must be chosen; own words alone won't do.
    public let required: Bool
    public let options: [Option]
    public init(
      key: String, prompt: String, header: String? = nil, multiSelect: Bool = false,
      freeText: Bool = true, required: Bool = false, options: [Option]
    ) {
      self.key = key
      self.prompt = prompt
      self.header = header
      self.multiSelect = multiSelect
      self.freeText = freeText
      self.required = required
      self.options = options
    }
  }
  public struct Option: Codable, Identifiable, Sendable, Equatable {
    public var id: String { value }
    public let value: String
    public let label: String
    public let description: String?
    public init(value: String, label: String, description: String? = nil) {
      self.value = value
      self.label = label
      self.description = description
    }
  }
}

/// What was chosen for one of a question's asks. One that was skipped is not sent.
public struct NessaQuestionChoice: Codable, Sendable, Equatable {
  public let key: String
  public let values: [String]
  public let ownWords: String?
  public init(key: String, values: [String], ownWords: String? = nil) {
    self.key = key
    self.values = values
    self.ownWords = ownWords
  }
}

/// The answer a person is putting together. Nothing is sent until they say so.
public struct QuestionAnswer: Sendable, Equatable {
  public let asks: [NessaQuestion.Ask]
  private var chosen: [String: Set<String>] = [:]
  private var words: [String: String] = [:]
  public init(_ question: NessaQuestion) { asks = question.asks }

  public func isChosen(_ value: String, of ask: NessaQuestion.Ask) -> Bool {
    chosen[ask.key]?.contains(value) == true
  }
  /// Chooses an option, or takes it back. Where only one may be chosen it replaces the other, and
  /// the person's own words with it.
  public mutating func toggle(_ value: String, of ask: NessaQuestion.Ask) {
    guard ask.options.contains(where: { $0.value == value }) else { return }
    if isChosen(value, of: ask) {
      chosen[ask.key]?.remove(value)
    } else if ask.multiSelect {
      chosen[ask.key, default: []].insert(value)
    } else {
      chosen[ask.key] = [value]
      if !ask.required { words[ask.key] = nil }
    }
  }
  public func ownWords(for ask: NessaQuestion.Ask) -> String { words[ask.key] ?? "" }
  /// The person's own words. They answer in place of a single choice that isn't needed.
  public mutating func say(_ text: String, for ask: NessaQuestion.Ask) {
    guard ask.freeText else { return }
    words[ask.key] = text
    if !ask.multiSelect, !ask.required, !Self.blank(text) { chosen[ask.key] = nil }
  }

  /// Whether the person may go on from `ask`: nothing it needs is missing.
  public func allows(_ ask: NessaQuestion.Ask) -> Bool {
    !ask.required || chosen[ask.key]?.isEmpty == false
  }
  public func answers(_ ask: NessaQuestion.Ask) -> Bool {
    chosen[ask.key]?.isEmpty == false || !Self.blank(ownWords(for: ask))
  }
  public var canSend: Bool { asks.contains(where: answers) && asks.allSatisfy(allows) }
  /// What is sent, in the order it was asked, with each ask's options in the order offered.
  public var choices: [NessaQuestionChoice] {
    asks.filter(answers).map { ask in
      let own = ownWords(for: ask).trimmingCharacters(in: .whitespacesAndNewlines)
      return NessaQuestionChoice(
        key: ask.key, values: ask.options.map(\.value).filter { isChosen($0, of: ask) },
        ownWords: own.isEmpty ? nil : own)
    }
  }
  private static func blank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }
}
