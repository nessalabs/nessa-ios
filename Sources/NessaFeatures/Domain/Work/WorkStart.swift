import Foundation

public enum AgentFreedom: String, CaseIterable, Sendable {
  /// Asks before it changes anything.
  case ask
  /// Works in its folder without asking.
  case auto
  /// Does anything the person could.
  case full
}

public struct AgentChoice: Identifiable, Hashable, Sendable {
  public struct Model: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public init(id: String, name: String) {
      self.id = id
      self.name = name
    }
  }
  public let id: String
  public let name: String
  public let models: [Model]
  public init(id: String, name: String, models: [Model]) {
    self.id = id
    self.name = name
    self.models = models
  }
}

/// Where a new chat's work happens: a branch, in the project's own folder or a copy of it.
public struct WorkBase: Hashable, Sendable {
  public let branch: String
  public let ownCopy: Bool
  public init(branch: String, ownCopy: Bool) {
    self.branch = branch
    self.ownCopy = ownCopy
  }
}

/// How a new chat starts; anything nil is left to the project's own choice.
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

/// `sessions.*`, `agents.*` and `projects.listBranches`: starting a chat and changing how it runs.
public protocol WorkStarting: Sendable {
  func agents() async throws -> [AgentChoice]
  func branches(of project: String) async throws -> [String]
  /// Makes the chat under `id`, which the caller chose, so a retry makes no second one.
  func start(_ id: String, as start: WorkStart) async throws
  func setModel(_ model: String, agent: String?, in chat: String) async throws
  func setFreedom(_ freedom: AgentFreedom, in chat: String) async throws
}
