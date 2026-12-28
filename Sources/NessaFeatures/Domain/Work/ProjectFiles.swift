import Foundation

/// A file or folder of a project, by its path from the project's folder.
public struct ProjectFile: Identifiable, Hashable, Sendable {
  public enum Kind: String, Sendable { case folder, file }
  public enum Change: String, Sendable { case added, modified, deleted }
  public var id: String { path }
  public let path: String
  public let kind: Kind
  public let size: Int?
  /// How it differs from the last commit; for a folder, that something in it does.
  public let change: Change?
  public var name: String { String(path.split(separator: "/").last ?? Substring(path)) }
  public init(path: String, kind: Kind, size: Int? = nil, change: Change? = nil) {
    self.path = path
    self.kind = kind
    self.size = size
    self.change = change
  }
}

/// One place a search found: a file by its name (`line` nil), or a line in it.
public struct FileMatch: Identifiable, Hashable, Sendable {
  public var id: String { "\(path):\(line ?? 0)" }
  public let path: String
  public let line: Int?
  public let text: String?
  public init(path: String, line: Int? = nil, text: String? = nil) {
    self.path = path
    self.line = line
    self.text = text
  }
}

/// One stretch of a file's bytes. `version` differs once the file was changed between two reads.
public enum ProjectFilePart: Equatable, Sendable {
  case bytes(Data, size: Int, version: String)
  case binary(size: Int)
  case missing
}

/// Where a project's folder stands in version control: its branch, and its repository on
/// GitHub; each nil where there is none.
public struct ProjectRepository: Equatable, Sendable {
  public let branch: String?
  public let name: GitHubRepository?
  public init(branch: String?, name: GitHubRepository?) {
    self.branch = branch
    self.name = name
  }
}

/// `projectFiles.*`: reading a project's folder. Nothing here writes: an agent does.
public protocol ProjectFilesGateway: Sendable {
  /// One folder's entries, folders first; `path` is "" for the project's own folder.
  func files(in project: String, at path: String, after: String?) async throws
    -> WorkPage<ProjectFile>
  func search(_ words: String, in project: String) async throws -> (matches: [FileMatch], cut: Bool)
  /// The file's bytes from `offset`, as many as one answer carries.
  func read(_ path: String, in project: String, from offset: Int) async throws -> ProjectFilePart
  func repository(of project: String) async throws -> ProjectRepository
}
