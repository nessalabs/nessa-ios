import Foundation

/// Starting and changing how a chat runs, on a computer's gateway.
struct GatewayWorkStarting: WorkStarting {
  let client: NessaGatewayClient

  func branches(of project: String) async throws -> WorkBranches {
    struct Words: Encodable { let projectId: String }
    struct Answer: Decodable {
      let items: [String]
      let current: String?
      let truncated: Bool
    }
    let answer: Answer = try await client.workRequest(
      "projects.listBranches", params: Words(projectId: project))
    return WorkBranches(names: answer.items, current: answer.current, cut: answer.truncated)
      .withoutChatCopies()
  }

  func setModel(_ model: String, agent: String?, in chat: String) async throws {
    struct Words: Encodable {
      let sessionId: String
      var requestId: String?
      let model: String
      let agent: String?
    }
    let _: Done = try await client.workAction(
      "sessions.setModel", Words(sessionId: chat, model: model, agent: agent)
    ) { $0.requestId = $1 }
  }

  func setFreedom(_ freedom: AgentFreedom, in chat: String) async throws {
    struct Words: Encodable {
      let sessionId: String
      var requestId: String?
      let mode: AgentFreedom
    }
    let _: Done = try await client.workAction(
      "sessions.setApprovalMode", Words(sessionId: chat, mode: freedom)
    ) { $0.requestId = $1 }
  }

  private struct Done: Decodable {}
}
