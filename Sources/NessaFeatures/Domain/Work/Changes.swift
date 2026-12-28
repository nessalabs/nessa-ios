import Foundation

/// One file a chat's work changed.
public struct ChangedFile: Identifiable, Hashable, Sendable {
  public enum Status: String, Sendable { case added, modified, deleted, renamed, submodule }
  public var id: String { path }
  public let path: String
  /// Its earlier path, for a renamed file.
  public let oldPath: String?
  public let status: Status
  public let additions: Int
  public let deletions: Int
  public let binary: Bool
  /// The file's exact contents on each side; reading a side names both.
  public let oldBlob: String?
  public let newBlob: String?
  public init(
    path: String, oldPath: String? = nil, status: Status, additions: Int, deletions: Int,
    binary: Bool = false, oldBlob: String? = nil, newBlob: String? = nil
  ) {
    self.path = path
    self.oldPath = oldPath
    self.status = status
    self.additions = additions
    self.deletions = deletions
    self.binary = binary
    self.oldBlob = oldBlob
    self.newBlob = newBlob
  }
}

/// A chat's changed files at one moment. Reading a file names `version`, and is refused as moved
/// once the folder changed again.
public struct ChangeList: Equatable, Sendable {
  public enum State: String, Sendable { case ready, moved, notRepository, elsewhere, folderMissing }
  public let state: State
  public let version: String?
  public let repository: String?
  public let branch: String?
  public let base: String?
  public let files: [ChangedFile]
  /// The totals of the whole list, which `files` may be only part of.
  public let count: Int
  public let additions: Int
  public let deletions: Int
  public let truncated: Bool
  public init(
    state: State, version: String? = nil, repository: String? = nil, branch: String? = nil,
    base: String? = nil, files: [ChangedFile] = [], count: Int = 0, additions: Int = 0,
    deletions: Int = 0, truncated: Bool = false
  ) {
    self.state = state
    self.version = version
    self.repository = repository
    self.branch = branch
    self.base = base
    self.files = files
    self.count = count
    self.additions = additions
    self.deletions = deletions
    self.truncated = truncated
  }
}

/// The agent's own guide through its changes: what it did, and the order to read it in.
public struct ChangeGuide: Equatable, Sendable {
  public struct Part: Identifiable, Equatable, Sendable {
    public let id: Int
    public let title: String
    public let text: String
    public let paths: [String]
    public init(id: Int, title: String, text: String, paths: [String]) {
      self.id = id
      self.title = title
      self.text = text
      self.paths = paths
    }
  }
  public let title: String
  public let summary: String
  public let points: [String]
  public let parts: [Part]
  /// Smaller changes the guide only names.
  public let rest: String?
  public init(title: String, summary: String, points: [String], parts: [Part], rest: String?) {
    self.title = title
    self.summary = summary
    self.points = points
    self.parts = parts
    self.rest = rest
  }
}

/// What reading one side of a changed file gave.
public enum ChangedFileText: Equatable, Sendable {
  case text(String)
  case binary, tooLarge, missing
  /// The folder changed since the list was read: read the list again.
  case moved
}

/// `changes.*`: what a chat's work changed.
public protocol ChangesGateway: Sendable {
  func changes(in chat: String) async throws -> ChangeList
  func guide(in chat: String) async throws -> ChangeGuide?
  /// Both sides of one file; a side the change doesn't have reads as an empty text.
  func contents(of file: ChangedFile, in chat: String, version: String) async throws
    -> (old: ChangedFileText, new: ChangedFileText)
}
