import Foundation

/// Where a chat's agent runs, as the gateway records it.
public struct ChatLease: Codable, Equatable, Sendable {
  public let environment: String?
  /// The other machine, where it runs on one.
  public let host: String?
  public init(environment: String?, host: String? = nil) {
    self.environment = environment
    self.host = host
  }

  /// What the person knows the place as; `computer` is their name for the gateway's own machine.
  public static func place(_ lease: ChatLease?, computer: String?) -> String {
    switch lease?.environment {
    case "org_sandbox": "Team sandbox"
    case "boat": "Cloud workspace"
    case "ssh": lease?.host ?? "Another computer"
    case "peer": "Another computer"
    default: computer ?? "Your computer"
    }
  }
}

/// Something a chat made, as its view lists it.
public struct ChatArtifact: Codable, Equatable, Identifiable, Sendable {
  public var id: String { artifactId }
  public let artifactId: String
  public let name: String
  public var title: String? = nil
  public let mediaType: String
  public init(artifactId: String, name: String, title: String? = nil, mediaType: String) {
    self.artifactId = artifactId
    self.name = name
    self.title = title
    self.mediaType = mediaType
  }
}
