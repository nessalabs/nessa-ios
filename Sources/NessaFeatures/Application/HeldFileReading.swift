import Foundation

/// A repository that reads back the bytes of a file a conversation holds (`artifacts.read`),
/// range by range, handing each range on as it arrives and never the whole file at once.
public protocol HeldFileReading: Sendable {
  /// Hands `file`'s bytes to `sink` in order, a range at a time, then checks the whole
  /// against its size and SHA-256: on a mismatch it throws `HeldFileError.integrity` after
  /// the last range, and what the sink kept must be thrown away.
  func readHeldFile(
    _ file: NessaUploadedFile, conversationID: String,
    into sink: @escaping @Sendable (Data) throws -> Void
  ) async throws
}

/// Why a file's bytes could not be handed back.
public enum HeldFileError: Error, Equatable, Sendable {
  /// Nothing names the file's bytes to the gateway, or the repository reads no files.
  case unavailable
  /// The conversation no longer holds the file.
  case notHeld
  /// The assembled bytes are not the ones named: another size or SHA-256.
  case integrity
}

extension MessagingService {
  /// Hands the bytes of a file in a chat to `sink` in order: the ones it carries, or the held
  /// file read from the gateway range by range.
  public func readFile(
    _ file: NessaFileAttachment, conversationID: String,
    into sink: @escaping @Sendable (Data) throws -> Void
  ) async throws {
    if let data = file.data { return try sink(data) }
    guard let held = file.held, let reader = repository as? any HeldFileReading else {
      throw HeldFileError.unavailable
    }
    try await reader.readHeldFile(held, conversationID: conversationID, into: sink)
  }
}
