import Foundation

/// Everything one computer offers around its chats: changed files, project files, GitHub,
/// terminals, the browser, artifacts, handoffs, starting work and alerts. Each is a port of its own,
/// `nil` where the connection has none; a screen asks its port what it may do.
public struct ProjectWork: Sendable {
  public var changes: (any ChangesGateway)?
  public var files: (any ProjectFilesGateway)?
  public var github: (any GitHubGateway)?
  public var artifacts: (any ArtifactsGateway)?
  public var terminals: (any TerminalsGateway)?
  public var browser: (any BrowserGateway)?
  public var handoffs: (any HandoffsGateway)?
  public var starting: (any WorkStarting)?
  public var phoneAlerts: (any PhoneAlertsGateway)?

  public init(
    changes: (any ChangesGateway)? = nil, files: (any ProjectFilesGateway)? = nil,
    github: (any GitHubGateway)? = nil, artifacts: (any ArtifactsGateway)? = nil,
    terminals: (any TerminalsGateway)? = nil, browser: (any BrowserGateway)? = nil,
    handoffs: (any HandoffsGateway)? = nil, starting: (any WorkStarting)? = nil,
    phoneAlerts: (any PhoneAlertsGateway)? = nil
  ) {
    self.changes = changes
    self.files = files
    self.github = github
    self.artifacts = artifacts
    self.terminals = terminals
    self.browser = browser
    self.handoffs = handoffs
    self.starting = starting
    self.phoneAlerts = phoneAlerts
  }
}

/// A computer's typed answer that it won't do something, by the code its protocol gives.
public struct WorkRefusal: Error, Equatable, Sendable {
  public let code: String
  public init(code: String) { self.code = code }
  /// The connected computer runs a Nessa that doesn't offer this yet.
  public static let notOffered = WorkRefusal(code: "unadvertised_method")
}

/// A page of a longer list, and where the next one starts.
public struct WorkPage<Item: Sendable>: Sendable {
  public var items: [Item]
  public var next: String?
  public init(items: [Item], next: String? = nil) {
    self.items = items
    self.next = next
  }
}
extension WorkPage: Equatable where Item: Equatable {}
