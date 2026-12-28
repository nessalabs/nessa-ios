import Foundation

/// A project's folders as they are read and opened, laid out as the rows to show. A change
/// rebuilds the rows in O(rows shown).
public struct ProjectFileTree: Equatable, Sendable {
  public struct Row: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
      case entry(ProjectFile, open: Bool)
      case reading
      /// The folder goes on after the rows above.
      case more
      case failed(String)
      case empty
    }
    public let id: String
    public let depth: Int
    /// The folder the row stands in.
    public let folder: String
    public let kind: Kind
  }

  private struct Folder: Equatable, Sendable {
    var items: [ProjectFile]
    var next: String?
  }
  private enum Read: Equatable, Sendable { case reading, failed(String) }

  private var folders: [String: Folder] = [:]
  private var reads: [String: Read] = [:]
  private var opened: Set<String> = []
  public private(set) var rows: [Row] = []

  public init() {}

  /// Whether the project's own folder has been read.
  public var ready: Bool { folders[""] != nil }

  /// The folders on screen, outermost first: the ones a refresh reads again.
  public var shown: [String] {
    [""] + rows.compactMap {
      if case .entry(let file, open: true) = $0.kind { return file.path }
      return nil
    }
  }

  /// Where the unread rest of `folder` starts; nil once it is read whole.
  public func next(of folder: String) -> String? { folders[folder]?.next }

  /// Opens or closes a folder, and says whether it still has to be read.
  public mutating func toggle(_ folder: String) -> Bool {
    if opened.remove(folder) == nil { opened.insert(folder) }
    layOut()
    return opened.contains(folder) && folders[folder] == nil && reads[folder] != .reading
  }

  /// Marks a read as begun; false while the same folder is already being read.
  public mutating func begin(_ folder: String) -> Bool {
    guard reads[folder] != .reading else { return false }
    reads[folder] = .reading
    layOut()
    return true
  }

  /// Takes what a read gave. `after` is where it started, nil for the folder's start, which
  /// replaces what was read before.
  public mutating func took(_ page: WorkPage<ProjectFile>, of folder: String, after: String?) {
    reads[folder] = nil
    if let after {
      if folders[folder]?.next == after {
        let known = Set(folders[folder]?.items.map(\.path) ?? [])
        folders[folder]?.items += page.items.filter { !known.contains($0.path) }
        folders[folder]?.next = page.next
      }
    } else {
      folders[folder] = Folder(items: page.items, next: page.next)
    }
    layOut()
  }

  /// A read that failed. What was read before stays; only a folder with a part missing says so.
  public mutating func failed(_ reason: String, of folder: String) {
    let whole = folders[folder] != nil && folders[folder]?.next == nil
    reads[folder] = whole ? nil : .failed(reason)
    layOut()
  }

  /// A read given up on before it answered.
  public mutating func dropped(_ folder: String) {
    guard reads[folder] == .reading else { return }
    reads[folder] = nil
    layOut()
  }

  private mutating func layOut() {
    var rows: [Row] = []
    add("", depth: 0, to: &rows)
    self.rows = rows
  }

  private func add(_ folder: String, depth: Int, to rows: inout [Row]) {
    let held = folders[folder]
    for item in held?.items ?? [] {
      let open = item.kind == .folder && opened.contains(item.path)
      rows.append(
        Row(id: item.path, depth: depth, folder: folder, kind: .entry(item, open: open)))
      if open { add(item.path, depth: depth + 1, to: &rows) }
    }
    func end(_ kind: Row.Kind) {
      rows.append(Row(id: "\(folder)/", depth: depth, folder: folder, kind: kind))
    }
    switch reads[folder] {
    case .failed(let reason): end(.failed(reason))
    case .reading where held == nil || held?.next != nil: end(.reading)
    case .reading, nil:
      if let held {
        if held.next != nil { end(.more) } else if held.items.isEmpty { end(.empty) }
      }
    }
  }
}
