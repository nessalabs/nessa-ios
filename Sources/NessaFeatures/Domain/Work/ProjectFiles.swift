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

public enum ProjectFileText: Equatable, Sendable {
  /// The file's text; `cut` when only its start was read.
  case text(String, cut: Bool)
  case binary(size: Int)
}

/// `projectFiles.*`: reading a project's folder. Nothing here writes: an agent does.
public protocol ProjectFilesGateway: Sendable {
  /// One folder's entries, folders first; `path` is "" for the project's own folder.
  func files(in project: String, at path: String, after: String?) async throws
    -> WorkPage<ProjectFile>
  func search(_ words: String, in project: String) async throws -> (matches: [FileMatch], cut: Bool)
  func read(_ path: String, in project: String) async throws -> ProjectFileText
  /// The branch checked out in the project's folder; nil outside a repository.
  func branch(of project: String) async throws -> String?
}
