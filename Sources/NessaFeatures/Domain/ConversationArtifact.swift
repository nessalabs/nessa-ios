import Foundation

/// A file supplied by an adapter. Missing content remains browseable as metadata.
public struct NessaFileAttachment: Codable, Sendable, Equatable {
  public let name: String
  public let mimeType: String
  public let data: Data?
  /// The stored file the conversation holds, for a file sent as an upload: what names its
  /// bytes to the gateway (`artifact.read`). Nil for a file whose bytes it never held.
  public let held: NessaUploadedFile?
  public init(name: String, mimeType: String, data: Data? = nil, held: NessaUploadedFile? = nil) {
    self.name = name
    self.mimeType = mimeType
    self.data = data
    self.held = held
  }
  /// A stored upload, by its own name and type.
  init(held file: NessaUploadedFile) {
    self.init(name: file.name, mimeType: file.mimeType, held: file)
  }
}

public struct ConversationArtifact: Identifiable, Sendable, Equatable {
  public enum Content: Sendable, Equatable {
    case image(NessaStoredAttachment)
    case file(NessaFileAttachment)
  }
  public let id: String
  public let turnID: String
  public let content: Content

  /// Preserve occurrences and conversation order, including repeated attachments.
  public static func collect(from turns: [NessaTurn]) -> [Self] {
    turns.flatMap { turn in
      let images = (turn.attachments ?? []).enumerated().map { index, image in
        Self(id: "\(turn.id):image:\(index)", turnID: turn.id, content: .image(image))
      }
      let files = (turn.files ?? []).enumerated().map { index, file in
        Self(id: "\(turn.id):file:\(index)", turnID: turn.id, content: .file(file))
      }
      let uploads = (turn.uploads ?? []).enumerated().map { index, file in
        Self(
          id: "\(turn.id):upload:\(index)", turnID: turn.id,
          content: .file(NessaFileAttachment(held: file)))
      }
      return images + files + uploads
    }
  }
}
