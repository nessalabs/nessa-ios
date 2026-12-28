import Foundation

/// One artifact in the computer's library.
public struct LibraryArtifact: Identifiable, Hashable, Sendable {
  public enum Kind: String, Sendable {
    case document, page, dashboard, text, word, spreadsheet, slides, pdf, image, video, audio
    case code, data, archive, other
  }
  public let id: String
  public let title: String
  public let kind: Kind
  public let mediaType: String
  public let size: Int
  public let version: Int
  /// The version's exact content, which a read names.
  public let digest: String
  public let chat: String?
  public let chatTitle: String?
  public let recordedAtMs: Double
  public init(
    id: String, title: String, kind: Kind, mediaType: String, size: Int, version: Int = 1,
    digest: String, chat: String? = nil, chatTitle: String? = nil, recordedAtMs: Double
  ) {
    self.id = id
    self.title = title
    self.kind = kind
    self.mediaType = mediaType
    self.size = size
    self.version = version
    self.digest = digest
    self.chat = chat
    self.chatTitle = chatTitle
    self.recordedAtMs = recordedAtMs
  }
}

public enum ArtifactSort: String, CaseIterable, Sendable { case newest, recent }

/// `artifacts.*`: what chats and people made, kept by the computer.
public protocol ArtifactsGateway: Sendable {
  func artifacts(
    in project: String, kind: LibraryArtifact.Kind?, sort: ArtifactSort, after: String?
  ) async throws -> WorkPage<LibraryArtifact>
  func artifact(_ id: String) async throws -> LibraryArtifact
  func versions(of id: String) async throws -> [LibraryArtifact]
  func bytes(of artifact: LibraryArtifact) async throws -> Data
  func markOpened(_ id: String) async throws
}
