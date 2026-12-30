import Foundation

/// One segment in the folder breadcrumb bar of ``FilesScreen``.
struct FileBreadcrumbSegment: Identifiable, Sendable, Equatable {
  var id: String { path }
  let name: String
  let path: String

  init(name: String, path: String) {
    self.name = name
    self.path = path
  }
}

/// Plain row value for one file or folder in ``FilesScreen``.
struct FileEntryRowValue: Identifiable, Sendable, Equatable {
  var id: String { path }
  let path: String
  let name: String
  let isFolder: Bool
  let detail: String?
  let changeLabel: String?
  let isSelected: Bool

  init(
    path: String,
    name: String,
    isFolder: Bool,
    detail: String? = nil,
    changeLabel: String? = nil,
    isSelected: Bool = false
  ) {
    self.path = path
    self.name = name
    self.isFolder = isFolder
    self.detail = detail
    self.changeLabel = changeLabel
    self.isSelected = isSelected
  }

  static func from(_ file: ProjectFile, isSelected: Bool = false) -> FileEntryRowValue {
    let changeLabel: String? = switch file.change {
    case .added: "A"
    case .modified: "M"
    case .deleted: "D"
    case nil: nil
    }
    return FileEntryRowValue(
      path: file.path,
      name: file.name,
      isFolder: file.kind == .folder,
      detail: file.kind == .folder ? nil : FilesValues.formatSize(file.size),
      changeLabel: changeLabel,
      isSelected: isSelected
    )
  }
}

/// Plain screen state for ``FilesScreen``.
struct FilesValues: Sendable, Equatable {
  let branch: String?
  let currentPath: String
  let breadcrumbs: [FileBreadcrumbSegment]
  let entries: [FileEntryRowValue]
  let isLoading: Bool
  let error: String?

  init(
    branch: String? = nil,
    currentPath: String = "",
    breadcrumbs: [FileBreadcrumbSegment]? = nil,
    entries: [FileEntryRowValue] = [],
    isLoading: Bool = false,
    error: String? = nil
  ) {
    self.branch = branch
    self.currentPath = currentPath
    self.breadcrumbs = breadcrumbs ?? Self.breadcrumbs(for: currentPath)
    self.entries = entries
    self.isLoading = isLoading
    self.error = error
  }

  /// Builds root-to-current breadcrumb segments for a relative folder path.
  static func breadcrumbs(for path: String, rootName: String = "Files") -> [FileBreadcrumbSegment] {
    var segments = [FileBreadcrumbSegment(name: rootName, path: "")]
    let parts = path.split(separator: "/").map(String.init).filter { !$0.isEmpty }
    var running = ""
    for part in parts {
      running = running.isEmpty ? part : "\(running)/\(part)"
      segments.append(FileBreadcrumbSegment(name: part, path: running))
    }
    return segments
  }

  /// Returns the parent folder path, or `nil` when already at root.
  static func parentPath(of path: String) -> String? {
    let parts = path.split(separator: "/").map(String.init).filter { !$0.isEmpty }
    guard !parts.isEmpty else { return nil }
    return parts.dropLast().joined(separator: "/")
  }

  /// Sorts folders before files, then alphabetically case-insensitively.
  static func sortEntries(_ files: [ProjectFile]) -> [ProjectFile] {
    files.sorted { lhs, rhs in
      if lhs.kind != rhs.kind {
        return lhs.kind == .folder
      }
      let order = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
      if order != .orderedSame {
        return order == .orderedAscending
      }
      return lhs.path < rhs.path
    }
  }

  /// Formats a byte count into a compact human-readable label.
  static func formatSize(_ bytes: Int?) -> String? {
    guard let bytes, bytes >= 0 else { return nil }
    if bytes < 1024 { return "\(bytes) B" }
    let kb = Double(bytes) / 1024
    if kb < 1024 {
      let tenths = Int((kb * 10).rounded())
      return tenths % 10 == 0 ? "\(tenths / 10) KB" : "\(tenths / 10).\(tenths % 10) KB"
    }
    let mb = kb / 1024
    let tenths = Int((mb * 10).rounded())
    return tenths % 10 == 0 ? "\(tenths / 10) MB" : "\(tenths / 10).\(tenths % 10) MB"
  }
}

/// Plain screen state for ``FileViewerScreen``.
struct FileViewerValues: Sendable, Equatable {
  let path: String
  let name: String
  let branch: String?
  let lineCount: Int
  let isBinary: Bool
  let isMissing: Bool
  let isLoading: Bool
  let error: String?

  init(
    path: String,
    branch: String? = nil,
    lineCount: Int = 0,
    isBinary: Bool = false,
    isMissing: Bool = false,
    isLoading: Bool = false,
    error: String? = nil
  ) {
    self.path = path
    self.name = String(path.split(separator: "/").last ?? Substring(path))
    self.branch = branch
    self.lineCount = lineCount
    self.isBinary = isBinary
    self.isMissing = isMissing
    self.isLoading = isLoading
    self.error = error
  }
}

/// Callbacks passed from ``FilesCoordinator`` into ``FilesScreen``.
@MainActor
struct FilesActions {
  let openFolder: (String) -> Void
  let openFile: (String) -> Void
  let navigateUp: () -> Void
  let refresh: () async -> Void

  init(
    openFolder: @escaping (String) -> Void = { _ in },
    openFile: @escaping (String) -> Void = { _ in },
    navigateUp: @escaping () -> Void = {},
    refresh: @escaping () async -> Void = {}
  ) {
    self.openFolder = openFolder
    self.openFile = openFile
    self.navigateUp = navigateUp
    self.refresh = refresh
  }
}

/// Callbacks passed from ``FileViewerCoordinator`` into ``FileViewerScreen``.
@MainActor
struct FileViewerActions {
  let back: (() -> Void)?
  let retry: () -> Void

  init(
    back: (() -> Void)? = nil,
    retry: @escaping () -> Void = {}
  ) {
    self.back = back
    self.retry = retry
  }
}
