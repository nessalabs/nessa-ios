import Foundation

/// How much an agent does before it asks. The gateway's own names for its presets.
public enum AgentFreedom: String, CaseIterable, Codable, Sendable {
  /// Asks before it changes anything.
  case ask
  /// Decides most things itself and asks about the rest.
  case auto
  /// Does anything the person could.
  case full
}

extension AgentFreedom: Comparable {
  public static func < (one: AgentFreedom, other: AgentFreedom) -> Bool {
    one.rank < other.rank
  }
  private var rank: Int {
    switch self {
    case .ask: 0
    case .auto: 1
    case .full: 2
    }
  }
}

/// A freedom one model offers, with what it means for that agent.
public struct FreedomChoice: Identifiable, Hashable, Codable, Sendable {
  public let id: AgentFreedom
  public let detail: String
  public init(id: AgentFreedom, detail: String) {
    self.id = id
    self.detail = detail
  }
}

/// Where a new chat's work happens: a branch, in the project's own folder or a copy of it.
public struct WorkBase: Hashable, Codable, Sendable {
  public let branch: String
  public let ownCopy: Bool
  public init(branch: String, ownCopy: Bool) {
    self.branch = branch
    self.ownCopy = ownCopy
  }
}

/// How a new chat starts; anything nil is left to the computer's own choice.
public struct WorkStart: Equatable, Sendable {
  public var project: String?
  public var agent: String?
  public var model: String?
  public var freedom: AgentFreedom?
  public var base: WorkBase?
  public init(
    project: String? = nil, agent: String? = nil, model: String? = nil,
    freedom: AgentFreedom? = nil, base: WorkBase? = nil
  ) {
    self.project = project
    self.agent = agent
    self.model = model
    self.freedom = freedom
    self.base = base
  }
}

/// A project's branches, and the one checked out in its folder.
public struct WorkBranches: Equatable, Sendable {
  public let names: [String]
  public let current: String?
  /// The project has more branches than are named here.
  public let cut: Bool
  public init(names: [String], current: String? = nil, cut: Bool = false) {
    self.names = names
    self.current = current
    self.cut = cut
  }

  /// Without the copies the computer made for its chats, which nobody starts from.
  func withoutChatCopies() -> WorkBranches {
    WorkBranches(
      names: names.filter { $0 == current || !$0.hasPrefix("nessa/chat-") }, current: current,
      cut: cut)
  }

  /// Whether a chat may be asked to start from this branch. Where some are left out the computer
  /// decides, and refuses a name it doesn't have.
  public func mayHold(_ name: String) -> Bool { cut || names.contains(name) }

  /// The branches these words find. Where some are left out, the words themselves too: they may
  /// be the whole name of one of those.
  public func found(by words: String) -> [String] {
    let words = words.trimmingCharacters(in: .whitespaces)
    guard !words.isEmpty else { return names }
    let found = names.filter { $0.localizedCaseInsensitiveContains(words) }
    return cut && !names.contains(words) ? found + [words] : found
  }
}

/// `projects.listBranches`, `sessions.setModel` and `sessions.setApprovalMode`: what a chat can
/// start from, and changing how one runs. The chat itself is made by the store, whose saved
/// command carries the whole `WorkStart`.
public protocol WorkStarting: Sendable {
  func branches(of project: String) async throws -> WorkBranches
  func setModel(_ model: String, agent: String?, in chat: String) async throws
  func setFreedom(_ freedom: AgentFreedom, in chat: String) async throws
}
