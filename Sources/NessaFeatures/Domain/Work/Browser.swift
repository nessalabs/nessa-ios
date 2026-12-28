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
public struct LocalPageHeader: Equatable, Sendable {
  public let name: String
  public let value: String
  public init(_ name: String, _ value: String) {
    self.name = name
    self.value = value
  }
}
public struct LocalPageAnswer: Equatable, Sendable {
  public let status: Int
  public let headers: [LocalPageHeader]
  public let body: Data
  /// The computer gave only the body's start, because all of it is too large to carry.
  public let truncated: Bool
  public init(status: Int, headers: [LocalPageHeader], body: Data, truncated: Bool = false) {
    self.status = status
    self.headers = headers
    self.body = body
    self.truncated = truncated
  }
}

/// A server on the computer, reachable from this phone's web view at `url` for as long as it is
/// held. Only a request carrying the cookie is passed on, so no other app on the phone gets
/// through.
public protocol LocalPageSite: Sendable {
  var url: URL { get }
  var cookie: (name: String, value: String) { get }
  /// Listens again after the phone slept, at the same address.
  func resume() async throws
}

/// `browserPages.*` and `localPages.*`: the computer's pages, and its local servers.
public protocol BrowserGateway: Sendable {
  func pages(of project: String) async throws -> [BrowserPageEntry]
  /// Asks a server listening on the computer's own loopback.
  func load(_ request: LocalPageRequest, for project: String) async throws -> LocalPageAnswer
  /// Makes such a server reachable from this phone's web view.
  func serve(_ address: LocalPageAddress, of project: String) async throws -> any LocalPageSite
}
