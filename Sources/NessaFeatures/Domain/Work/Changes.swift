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
  /// Stands in for `newBlob` where the file is too large to be hashed.
  public let largeStamp: String?
  public init(
    path: String, oldPath: String? = nil, status: Status, additions: Int, deletions: Int,
    binary: Bool = false, oldBlob: String? = nil, newBlob: String? = nil, largeStamp: String? = nil
  ) {
    self.path = path
    self.oldPath = oldPath
    self.status = status
    self.additions = additions
    self.deletions = deletions
    self.binary = binary
    self.oldBlob = oldBlob
    self.newBlob = newBlob
    self.largeStamp = largeStamp
  }

  public var name: String { path.split(separator: "/").last.map(String.init) ?? path }
  /// The folder it is in, empty at the repository's top.
  public var folder: String { path.split(separator: "/").dropLast().joined(separator: "/") }
  /// Both sides' exact contents: the diff a person looks at. While it is the same, so is the diff.
  public var sides: String { [oldBlob ?? "", newBlob ?? largeStamp ?? ""].joined(separator: " ") }
}

/// A chat's changed files at one moment. Reading a file names `version`, and is refused as moved
/// once the folder changed again.
public struct ChangeList: Equatable, Sendable {
  public enum State: String, Sendable { case ready, moved, notRepository, elsewhere, folderMissing }
  public let state: State
  public let version: String?
  /// The repository's folder on the computer, which every path is inside.
  public let root: String?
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
    state: State, version: String? = nil, root: String? = nil, repository: String? = nil, branch: String? = nil,
    base: String? = nil, files: [ChangedFile] = [], count: Int = 0, additions: Int = 0,
    deletions: Int = 0, truncated: Bool = false
  ) {
    self.state = state
    self.version = version
    self.root = root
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
  /// A file to read, and which of its lines when not all of them. The lines are the new
  /// file's, or the old one's where the file is gone.
  public struct File: Hashable, Sendable {
    public let path: String
    public let lines: ClosedRange<Int>?
    public init(_ path: String, lines: ClosedRange<Int>? = nil) {
      self.path = path
      self.lines = lines
    }
  }
  public struct Part: Identifiable, Equatable, Sendable {
    public let id: Int
    public let title: String
    public let text: String
    public let files: [File]
    public init(id: Int, title: String, text: String, files: [File]) {
      self.id = id
      self.title = title
      self.text = text
      self.files = files
    }
  }
  /// Changes outside the story, named in groups. `rest` names the group of every file nothing
  /// else names.
  public struct Smaller: Equatable, Sendable {
    public struct Group: Equatable, Sendable {
      public let title: String
      public let files: [File]
      public init(title: String, files: [File]) {
        self.title = title
        self.files = files
      }
    }
    public let summary: String
    public let groups: [Group]
    public let rest: String?
    public init(summary: String, groups: [Group], rest: String? = nil) {
      self.summary = summary
      self.groups = groups
      self.rest = rest
    }
  }
  public let title: String
  public let summary: String
  public let points: [String]
  public let parts: [Part]
  public let smaller: Smaller?
  /// The list it was written for, in the repository at `root`.
  public let version: String?
  public let root: String?
  public init(
    title: String, summary: String, points: [String], parts: [Part], smaller: Smaller? = nil,
    version: String? = nil, root: String? = nil
  ) {
    self.title = title
    self.summary = summary
    self.points = points
    self.parts = parts
    self.smaller = smaller
    self.version = version
    self.root = root
  }

  /// The smaller groups with the files nothing names added as the last one.
  public func smallerGroups(in list: ChangeList) -> [Smaller.Group] {
    guard let smaller else { return [] }
    guard let rest = smaller.rest else { return smaller.groups }
    let named = Set((parts.flatMap(\.files) + smaller.groups.flatMap(\.files)).map(\.path))
    let others = list.files.filter { !named.contains($0.path) }.map { File($0.path) }
    return others.isEmpty ? smaller.groups : smaller.groups + [.init(title: rest, files: others)]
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
  /// `nil` where the agent wrote none.
  func guide(in chat: String) async throws -> ChangeGuide?
  /// Both sides of one file; a side the change doesn't have reads as an empty text.
  func contents(of file: ChangedFile, in chat: String, version: String) async throws
    -> (old: ChangedFileText, new: ChangedFileText)
}
