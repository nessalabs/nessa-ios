import Foundation

actor SampleWorkStarting: WorkStarting {
  static let agents: [AgentProfile] = {
    let freedoms = [
      FreedomChoice(id: .ask, detail: "Reads freely and asks before it changes anything."),
      FreedomChoice(id: .auto, detail: "Settles most requests itself and asks about the rest."),
      FreedomChoice(id: .full, detail: "Runs everything without asking."),
    ]
    func model(_ id: String, _ name: String) -> AgentModel {
      AgentModel(id: id, displayName: name, supportsImages: true, freedoms: freedoms)
    }
    return [
      AgentProfile(
        id: "claude", displayName: "Claude", defaultModel: "opus",
        models: [model("opus", "Opus"), model("sonnet", "Sonnet")]),
      AgentProfile(
        id: "codex", displayName: "Codex", defaultModel: "gpt", models: [model("gpt", "GPT")]),
    ]
  }()

  func branches(of project: String) -> WorkBranches {
    WorkBranches(names: ["main", "split-panes", "chat-history"], current: "main")
  }
  func setModel(_ model: String, agent: String?, in chat: String) {}
  func setFreedom(_ freedom: AgentFreedom, in chat: String) {}
}
