import Foundation

/// A page open in the computer's browser, or one visited there.
public struct BrowserPageEntry: Identifiable, Hashable, Sendable {
  public let id: String
  public let title: String
  public let address: String
  public let open: Bool
  public let visitedAtMs: Double
  public init(id: String, title: String, address: String, open: Bool, visitedAtMs: Double) {
    self.id = id
    self.title = title
    self.address = address
    self.open = open
    self.visitedAtMs = visitedAtMs
  }

  /// Whether `address` is served by the computer itself, which only it can reach.
  public static func isLocal(_ address: String) -> Bool {
    let text = address.contains("://") ? address : "http://\(address)"
    guard let host = URLComponents(string: text)?.host?.lowercased() else { return false }
    return ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host) || host.hasSuffix(".localhost")
  }
}

/// One request the phone's web view makes to a server on the computer, and its answer.
public struct LocalPageRequest: Equatable, Sendable {
  public let port: Int
  public let method: String
  /// The path and query, starting with "/".
  public let path: String
  public let headers: [String: String]
  public let body: Data?
  public init(
    port: Int, method: String = "GET", path: String, headers: [String: String] = [:],
    body: Data? = nil
  ) {
    self.port = port
    self.method = method
    self.path = path
    self.headers = headers
    self.body = body
  }
}
public struct LocalPageAnswer: Equatable, Sendable {
  public let status: Int
  public let headers: [String: String]
  public let body: Data
  public init(status: Int, headers: [String: String], body: Data) {
    self.status = status
    self.headers = headers
    self.body = body
  }
}

/// `browserPages.*` and `localPages.*`: the computer's pages, and its local servers.
public protocol BrowserGateway: Sendable {
  func pages(of project: String) async throws -> [BrowserPageEntry]
  /// Asks a server listening on the computer's own loopback.
  func load(_ request: LocalPageRequest, for project: String) async throws -> LocalPageAnswer
}
