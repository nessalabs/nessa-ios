import Foundation

/// The gateway's `browserPages.*` and `localPages.*`.
struct GatewayBrowser: BrowserGateway {
  let client: NessaGatewayClient

  func pages(of project: String) async throws -> [BrowserPageEntry] {
    let answer: Pages = try await client.workRequest(
      "browserPages.list", params: List(projectId: project))
    return answer.items.map {
      BrowserPageEntry(
        id: $0.pageId, title: $0.title, address: $0.address, open: $0.open,
        visitedAtMs: $0.visitedAtMs)
    }
  }

  func load(_ request: LocalPageRequest, for project: String) async throws -> LocalPageAnswer {
    let answer: Answer = try await client.workRequest(
      "localPages.request",
      params: Request(
        requestId: UUID().uuidString.lowercased(), projectId: project, port: request.port,
        method: request.method, path: request.path,
        headers: request.headers.map { Header(name: $0.key, value: $0.value) },
        body: request.body))
    var body = answer.body
    while !answer.truncated, body.count < answer.size, let id = answer.answerId {
      let more: Part = try await client.workRequest(
        "localPages.read", params: Read(answerId: id, offset: body.count))
      guard !more.body.isEmpty else { throw NessaGatewayError.invalidFrame }
      body += more.body
    }
    guard answer.truncated || body.count == answer.size else {
      throw NessaGatewayError.invalidFrame
    }
    return LocalPageAnswer(
      status: answer.status, headers: answer.headers.map { LocalPageHeader($0.name, $0.value) },
      body: body, truncated: answer.truncated)
  }

  private struct List: Encodable { let projectId: String }
  private struct Pages: Decodable {
    struct Page: Decodable {
      let pageId, title, address: String
      let open: Bool
      let visitedAtMs: Double
    }
    let items: [Page]
  }
  private struct Header: Codable { let name, value: String }
  private struct Request: Encodable {
    let requestId, projectId: String
    let port: Int
    let method, path: String
    let headers: [Header]
    let body: Data?
  }
  private struct Answer: Decodable {
    let status, size: Int
    let headers: [Header]
    let truncated: Bool
    let body: Data
    let answerId: String?
  }
  private struct Read: Encodable {
    let answerId: String
    let offset: Int
  }
  private struct Part: Decodable { let body: Data }
}
