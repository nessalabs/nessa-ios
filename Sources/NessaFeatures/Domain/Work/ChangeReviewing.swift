import Foundation

/// Which diffs this phone's person has reviewed. A mark is for the exact diff in its repository:
/// a file that changed again counts as not reviewed.
public struct ReviewMarks: Equatable, Sendable {
  /// The oldest marks make room for new ones past this many.
  public static let limit = 1_000
  public private(set) var kept: [String]
  private var known: Set<String>

  public init(_ kept: [String] = []) {
    self.kept = Array(kept.suffix(Self.limit))
    known = Set(self.kept)
  }

  private static func mark(_ file: ChangedFile, root: String?, gateway: String) -> String {
    [gateway, root ?? "", file.path, file.sides].joined(separator: "\u{1F}")
  }

  public func has(_ file: ChangedFile, root: String?, gateway: String) -> Bool {
    known.contains(Self.mark(file, root: root, gateway: gateway))
  }

  public mutating func set(
    _ reviewed: Bool, _ files: [ChangedFile], root: String?, gateway: String
  ) {
    let marks = files.map { Self.mark($0, root: root, gateway: gateway) }
    let changed = Set(marks)
    self = ReviewMarks(kept.filter { !changed.contains($0) } + (reviewed ? marks : []))
  }
}

/// A list's files as they are read: by folder, in the list's order.
public struct ReviewOrder: Equatable, Sendable {
  public struct Folder: Identifiable, Equatable, Sendable {
    public var id: String { path }
    public let path: String
    public let files: [ChangedFile]
  }
  public let folders: [Folder]
  public let files: [ChangedFile]

  public init(_ files: [ChangedFile]) {
    var order: [String] = []
    var byFolder: [String: [ChangedFile]] = [:]
    for file in files {
      if byFolder[file.folder] == nil { order.append(file.folder) }
      byFolder[file.folder, default: []].append(file)
    }
    folders = order.map { Folder(path: $0, files: byFolder[$0] ?? []) }
    self.files = folders.flatMap(\.files)
  }

  public func index(of path: String) -> Int? { files.firstIndex { $0.path == path } }

  /// The file to go on to: the one after `path`, then back to the first not yet reviewed.
  public func next(after path: String, reviewed: (ChangedFile) -> Bool) -> ChangedFile? {
    guard let index = index(of: path) else { return files.first }
    if index + 1 < files.count { return files[index + 1] }
    return files.first { $0.path != path && !reviewed($0) }
  }

  public func firstOpen(_ reviewed: (ChangedFile) -> Bool) -> ChangedFile? {
    files.first { !reviewed($0) }
  }

  /// The file to begin with: the first not yet reviewed, or the first once all are.
  public func start(_ reviewed: (ChangedFile) -> Bool) -> ChangedFile? {
    firstOpen(reviewed) ?? files.first
  }
}
