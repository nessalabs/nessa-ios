import Foundation

actor SampleWorkStarting: WorkStarting {
  func agents() -> [AgentChoice] {
    [
      AgentChoice(
        id: "claude", name: "Claude",
        models: [.init(id: "opus", name: "Opus"), .init(id: "sonnet", name: "Sonnet")]),
      AgentChoice(id: "codex", name: "Codex", models: [.init(id: "gpt", name: "GPT")]),
    ]
  }
  func branches(of project: String) -> [String] { ["main", "split-panes"] }
  func start(_ id: String, as start: WorkStart) {}
  func setModel(_ model: String, agent: String?, in chat: String) {}
  func setFreedom(_ freedom: AgentFreedom, in chat: String) {}
}
