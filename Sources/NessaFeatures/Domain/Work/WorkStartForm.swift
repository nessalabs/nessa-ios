import Foundation

/// What the person last chose for a project, kept so the next chat starts the same way.
public struct WorkStartHabit: Equatable, Sendable {
  public var agent: String?
  public var model: String?
  public var freedom: AgentFreedom?
  public var ownCopy = false
  public init(
    agent: String? = nil, model: String? = nil, freedom: AgentFreedom? = nil, ownCopy: Bool = false
  ) {
    self.agent = agent
    self.model = model
    self.freedom = freedom
    self.ownCopy = ownCopy
  }
  private enum Key { static let agent = "agent", model = "model", freedom = "freedom", copy = "copy" }
  public init(saved: [String: String]) {
    self.init(
      agent: saved[Key.agent], model: saved[Key.model],
      freedom: saved[Key.freedom].flatMap(AgentFreedom.init), ownCopy: saved[Key.copy] != nil)
  }
  public var saved: [String: String] {
    var saved: [String: String] = [:]
    saved[Key.agent] = agent
    saved[Key.model] = model
    saved[Key.freedom] = freedom?.rawValue
    if ownCopy { saved[Key.copy] = "own" }
    return saved
  }
}

/// The choices of a new chat. What the person picked holds while the computer still offers it;
/// where it doesn't, the choice falls back the way the computer itself would choose, so what is
/// shown is always what `start` asks for.
public struct WorkStartForm: Equatable, Sendable {
  public private(set) var project: NessaChannel?
  /// The computer's agents, its default one first.
  public var agents: [AgentProfile] = []
  /// Nil until read, and where the project has no repository.
  public var branches: WorkBranches?
  private var picked: WorkStartHabit
  private var branch: String?

  public init(project: NessaChannel?, habit: WorkStartHabit = WorkStartHabit()) {
    self.project = project
    self.picked = habit
  }

  public mutating func move(to project: NessaChannel?, habit: WorkStartHabit) {
    self = WorkStartForm(project: project, habit: habit)
  }
  public mutating func pick(agent: String, model: String?) {
    picked.agent = agent
    picked.model = model
  }
  public mutating func pick(_ freedom: AgentFreedom) { picked.freedom = freedom }
  /// Nil works in the project's folder, on the branch it has.
  public mutating func pick(ownCopyOf branch: String?) {
    picked.ownCopy = branch != nil
    self.branch = branch
  }

  public var agent: AgentProfile? {
    let offered = [picked.agent, project?.agent].compactMap { id in agents.first { $0.id == id } }
    return offered.first ?? agents.first
  }
  public var model: AgentModel? {
    guard let agent else { return nil }
    if agent.id == picked.agent, let chosen = agent.models.first(where: { $0.id == picked.model }) {
      return chosen
    }
    return agent.models.first { $0.id == agent.phoneModel }
  }
  public var freedoms: [FreedomChoice] { model?.freedoms ?? [] }
  /// The first the model offers is the most careful one.
  public var freedom: AgentFreedom? {
    (freedoms.first { $0.id == picked.freedom } ?? freedoms.first)?.id
  }
  /// Nil for the project's folder as it is.
  public var base: WorkBase? {
    guard picked.ownCopy, let branches else { return nil }
    let wanted = [branch, branches.current].compactMap { $0 }.first(where: branches.names.contains)
    return (wanted ?? branches.names.first).map { WorkBase(branch: $0, ownCopy: true) }
  }

  /// What to keep for the next chat in this project.
  public var habit: WorkStartHabit { picked }
  public var start: WorkStart {
    WorkStart(
      project: project?.id, agent: agent?.id, model: model?.id, freedom: freedom, base: base)
  }
}

extension AgentProfile {
  /// The agent and one of its models as one name: "Claude, Opus", or the model's own name where
  /// that already says the agent.
  public func label(with model: AgentModel?) -> String {
    guard let model else { return displayName }
    return model.displayName.localizedCaseInsensitiveContains(displayName)
      ? model.displayName : "\(displayName), \(model.displayName)"
  }
}
