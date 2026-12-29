import Foundation

/// Gateway wire schema; translated into provider-independent identities and capabilities.
struct GatewayAgentDTO: Decodable {
  let agent: String
  let defaultModel: String
  let models: [GatewayAgentModelDTO]
  var profile: AgentProfile {
    AgentProfile(
      id: agent, displayName: agent.capitalized, defaultModel: defaultModel,
      models: models.map {
        AgentModel(
          id: $0.modelId, displayName: $0.displayName,
          supportsImages: $0.imageInput,
          freedoms: ($0.approvalModes ?? []).compactMap(\.choice),
          unlisted: $0.unlisted ?? false)
      })
  }
}
struct GatewayAgentModelDTO: Decodable {
  let modelId: String
  let displayName: String
  let imageInput: Bool
  let approvalModes: [Mode]?
  let unlisted: Bool?
  /// One preset; a name this build doesn't know is not offered.
  struct Mode: Decodable {
    let id: String
    let description: String
    var choice: FreedomChoice? {
      AgentFreedom(rawValue: id).map { FreedomChoice(id: $0, detail: description) }
    }
  }
}
struct GatewayAgentListDTO: Decodable {
  let items: [GatewayAgentDTO]
  /// The agent a chat runs on when nothing names one.
  let defaultAgent: String?
  /// The default agent first, the rest as the gateway lists them.
  var profiles: [AgentProfile] {
    let profiles = items.map(\.profile)
    return profiles.filter { $0.id == defaultAgent } + profiles.filter { $0.id != defaultAgent }
  }
}
