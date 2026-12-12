import Foundation

/// A repository that reads back the bytes of a file a conversation holds (`artifact.read`),
/// range by range, and checks the whole against its size and digest before handing it out.
public protocol HeldFileReading: Sendable {
  /// The whole of `file`, verified. `progress` hears how many bytes have arrived so far.
  func heldFileData(
    _ file: NessaUploadedFile, conversationID: String,
    progress: @escaping @Sendable (Int) -> Void
  ) async throws -> Data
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
  /// The bytes of a file in a chat: the ones it carries, or the held file read from the
  /// gateway.
  public func fileData(
    for file: NessaFileAttachment, conversationID: String,
    progress: @escaping @Sendable (Int) -> Void = { _ in }
  ) async throws -> Data {
    if let data = file.data { return data }
    guard let held = file.held, let reader = repository as? any HeldFileReading else {
      throw HeldFileError.unavailable
    }
    return try await reader.heldFileData(held, conversationID: conversationID, progress: progress)
  }
}
