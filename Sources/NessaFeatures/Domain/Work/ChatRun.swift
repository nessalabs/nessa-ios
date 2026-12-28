import Foundation

/// How a chat runs, as the gateway's view of it says: its agent and model, how much it may do,
/// and a change of either that is still being made.
public struct ChatRun: Codable, Sendable, Equatable {
  public var agent: String
  public var model: String
  public var freedom: AgentFreedom
  /// What the chat's model offers.
  public var freedoms: [FreedomChoice]
  public var modelChange: ModelChange?
  public var freedomChange: FreedomChange?

  public struct ModelChange: Codable, Sendable, Equatable {
    public let requestedModel: String
  }
  public struct FreedomChange: Codable, Sendable, Equatable {
    public let requestedMode: AgentFreedom
  }

  /// The model and freedom the chat is on its way to; the ones it has when nothing is changing.
  public var nextModel: String { modelChange?.requestedModel ?? model }
  public var nextFreedom: AgentFreedom { freedomChange?.requestedMode ?? freedom }

  public init(
    agent: String, model: String, freedom: AgentFreedom, freedoms: [FreedomChoice],
    modelChange: ModelChange? = nil, freedomChange: FreedomChange? = nil
  ) {
    self.agent = agent
    self.model = model
    self.freedom = freedom
    self.freedoms = freedoms
    self.modelChange = modelChange
    self.freedomChange = freedomChange
  }

  private enum CodingKeys: String, CodingKey {
    case agent, model, modelChange
    case freedom = "approvalMode", freedoms = "approvalModes", freedomChange = "approvalModeChange"
  }
  private struct Mode: Codable {
    let id: String
    let description: String
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    agent = try values.decode(String.self, forKey: .agent)
    model = try values.decode(String.self, forKey: .model)
    freedom = try values.decode(AgentFreedom.self, forKey: .freedom)
    freedoms = try values.decode([Mode].self, forKey: .freedoms).compactMap { mode in
      AgentFreedom(rawValue: mode.id).map { FreedomChoice(id: $0, detail: mode.description) }
    }
    modelChange = try values.decodeIfPresent(ModelChange.self, forKey: .modelChange)
    freedomChange = try values.decodeIfPresent(FreedomChange.self, forKey: .freedomChange)
  }

  public func encode(to encoder: any Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(agent, forKey: .agent)
    try values.encode(model, forKey: .model)
    try values.encode(freedom, forKey: .freedom)
    try values.encode(
      freedoms.map { Mode(id: $0.id.rawValue, description: $0.detail) }, forKey: .freedoms)
    try values.encodeIfPresent(modelChange, forKey: .modelChange)
    try values.encodeIfPresent(freedomChange, forKey: .freedomChange)
  }
}
