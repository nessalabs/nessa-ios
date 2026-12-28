import Foundation

/// One version of an artifact in the computer's library; the list gives each one's newest.
public struct LibraryArtifact: Identifiable, Hashable, Sendable {
  /// What the computer says it is, by its media type.
  public enum Kind: String, CaseIterable, Sendable {
    case document, page, dashboard, text, word, spreadsheet, slides, pdf, image, video, audio
    case code, data, archive, other

    /// The computer's own rule, for a version, which it tells without a kind.
    public init(mediaType: String) {
      let essence = mediaType.prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces).lowercased()
      let office = "application/vnd.openxmlformats-officedocument."
      self =
        switch essence {
        case "text/markdown": .document
        case "text/html", "application/xhtml+xml": .page
        case "application/vnd.nessa.dashboard+json": .dashboard
        case "text/plain": .text
        case office + "wordprocessingml.document": .word
        case "text/csv", office + "spreadsheetml.sheet": .spreadsheet
        case office + "presentationml.presentation": .slides
        case "application/pdf": .pdf
        case "text/css", "text/javascript": .code
        case "application/json", "application/xml": .data
        case "application/zip": .archive
        case _ where essence.hasPrefix("image/"): .image
        case _ where essence.hasPrefix("video/"): .video
        case _ where essence.hasPrefix("audio/"): .audio
        default: .other
        }
    }
  }
  public let id: String
  /// The file's name, whose ending says how it is read.
  public let name: String
  public let title: String
  public let kind: Kind
  public let mediaType: String
  public let size: Int
  public let version: Int
  /// The version's exact content, which a read names.
  public let digest: String
  /// The chat that shows it, while one does.
  public let chat: String?
  public let chatTitle: String?
  public let recordedAtMs: Double
  public init(
    id: String, name: String, title: String? = nil, kind: Kind, mediaType: String, size: Int,
    version: Int = 1, digest: String, chat: String? = nil, chatTitle: String? = nil,
    recordedAtMs: Double
  ) {
    self.id = id
    self.name = name
    self.title = title ?? name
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

/// Which of a project's artifacts are listed, and in what order.
public struct ArtifactFilter: Hashable, Sendable {
  public var kind: LibraryArtifact.Kind?
  public var sort: ArtifactSort
  /// Words the name holds; empty lists all.
  public var words: String
  public init(kind: LibraryArtifact.Kind? = nil, sort: ArtifactSort = .newest, words: String = "") {
    self.kind = kind
    self.sort = sort
    self.words = words
  }
  /// The words as the computer takes them: trimmed, at most 128 characters, `nil` for none.
  public var query: String? {
    let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : String(trimmed.prefix(128))
  }
  public var narrows: Bool { kind != nil || query != nil }
}

public struct ArtifactPage: Equatable, Sendable {
  public var items: [LibraryArtifact]
  /// Where the next page starts; `nil` after the last.
  public var next: String?
  /// The kinds there are to choose from, on a first page that knows them.
  public var kinds: [LibraryArtifact.Kind]?
  public init(items: [LibraryArtifact], next: String? = nil, kinds: [LibraryArtifact.Kind]? = nil) {
    self.items = items
    self.next = next
    self.kinds = kinds
  }
}

/// `artifacts.*`: what chats and people made, kept by the computer.
public protocol ArtifactsGateway: Sendable {
  func artifacts(in project: String, matching filter: ArtifactFilter, after: String?) async throws
    -> ArtifactPage
  /// Every version of one artifact with the chat that shows it, the newest first and never empty.
  func versions(of id: String) async throws -> [LibraryArtifact]
  /// Hands a version's bytes to `sink` in order; throws unless they are exactly the ones named.
  func read(_ artifact: LibraryArtifact, into sink: @escaping @Sendable (Data) throws -> Void)
    async throws
  /// Puts it first in the recent order.
  func markOpened(_ id: String) async throws
}
