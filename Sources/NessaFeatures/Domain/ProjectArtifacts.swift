import Foundation

/// What an artifact is, read from its type: a picture, a document, code, data, or a file.
public enum ArtifactKind: String, Sendable, Equatable, CaseIterable {
  case image, document, code, data, file

  public var title: String {
    switch self {
    case .image: "Image"
    case .document: "Document"
    case .code: "Code"
    case .data: "Data"
    case .file: "File"
    }
  }

  private static let codeExtensions: Set<String> = [
    "swift", "js", "ts", "tsx", "jsx", "py", "rb", "go", "rs", "java", "kt", "c", "h", "cpp",
    "m", "sh", "html", "css", "sql", "diff", "patch",
  ]
  private static let dataExtensions: Set<String> = ["json", "csv", "tsv", "xml", "yaml", "yml"]
  private static let documentExtensions: Set<String> = [
    "md", "markdown", "txt", "pdf", "doc", "docx", "rtf", "pages",
  ]

  /// The kind a file's MIME type and name say it is; its extension decides where the MIME type
  /// is generic (`application/octet-stream`, `text/plain` for code).
  public static func of(name: String, mimeType: String) -> ArtifactKind {
    let mime = mimeType.lowercased()
    let ext = (name as NSString).pathExtension.lowercased()
    if mime.hasPrefix("image/") { return .image }
    if codeExtensions.contains(ext) { return .code }
    if dataExtensions.contains(ext) || mime.contains("json") || mime.contains("csv") {
      return .data
    }
    if documentExtensions.contains(ext) || mime.hasPrefix("text/") || mime.contains("pdf")
      || mime.contains("word")
    {
      return .document
    }
    return .file
  }
}

/// One artifact on a project's Artifacts page: what it is, and the chat it came from.
public struct ProjectArtifact: Identifiable, Sendable, Equatable {
  public let id: String
  public let conversationID: String
  public let chatTitle: String
  public let artifact: ConversationArtifact
  /// When its chat last changed: turns carry no time of their own, so a chat's artifacts are
  /// dated by the chat.
  public let updatedAtMs: Double

  public var kind: ArtifactKind {
    switch artifact.content {
    case .image: .image
    case .file(let file): ArtifactKind.of(name: file.name, mimeType: file.mimeType)
    }
  }

  public var title: String {
    switch artifact.content {
    case .image: "Image"
    case .file(let file): file.name
    }
  }
}

/// A project's artifacts, newest first, under "This week" and "Earlier".
public struct ProjectArtifactSection: Identifiable, Sendable, Equatable {
  public enum Period: String, Sendable { case thisWeek = "This week", earlier = "Earlier" }
  public var id: Period { period }
  public let period: Period
  public let artifacts: [ProjectArtifact]
}

public enum ProjectArtifacts {
  /// One chat as the Artifacts page reads it: its row, its title and the view read of it.
  public struct Source: Sendable {
    public let conversation: NessaConversation
    public let title: String
    public let view: NessaConversationView?
    public init(conversation: NessaConversation, title: String, view: NessaConversationView?) {
      self.conversation = conversation
      self.title = title
      self.view = view
    }
  }

  static let week: TimeInterval = 7 * 86_400

  /// Every artifact the chats hold, newest first: chats by when they last changed, and within
  /// a chat its later turns first.
  public static func collect(_ sources: [Source]) -> [ProjectArtifact] {
    sources
      .sorted { $0.conversation.updatedAtMs > $1.conversation.updatedAtMs }
      .flatMap { source -> [ProjectArtifact] in
        let artifacts = ConversationArtifact.collect(from: source.view?.messages ?? [])
        return artifacts.reversed().map { artifact in
          ProjectArtifact(
            id: "\(source.conversation.id):\(artifact.id)",
            conversationID: source.conversation.id, chatTitle: source.title,
            artifact: artifact, updatedAtMs: source.conversation.updatedAtMs)
        }
      }
  }

  /// The artifacts split into the last seven days and before, each keeping its order; a
  /// period with nothing in it is left out.
  public static func sections(_ artifacts: [ProjectArtifact], now: Date = .now)
    -> [ProjectArtifactSection]
  {
    let cutoff = (now.timeIntervalSince1970 - week) * 1000
    let recent = artifacts.filter { $0.updatedAtMs >= cutoff }
    let earlier = artifacts.filter { $0.updatedAtMs < cutoff }
    var sections: [ProjectArtifactSection] = []
    if !recent.isEmpty { sections.append(.init(period: .thisWeek, artifacts: recent)) }
    if !earlier.isEmpty { sections.append(.init(period: .earlier, artifacts: earlier)) }
    return sections
  }
}
