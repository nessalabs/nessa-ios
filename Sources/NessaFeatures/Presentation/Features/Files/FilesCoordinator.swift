import Foundation
import SwiftUI

/// Coordinator that loads project folders via ``ProjectFilesGateway`` and projects
/// ``FilesValues`` into ``FilesScreen``.
struct FilesCoordinator: View {
  let gateway: any ProjectFilesGateway
  let projectID: String
  var selectedPath: String? = nil
  let onOpenFile: (String) -> Void

  @State private var currentPath = ""
  @State private var searchQuery = ""
  @State private var branch: String?
  @State private var rawFiles: [ProjectFile] = []
  @State private var isLoading = false
  @State private var error: String?

  var body: some View {
    let filtered = filteredEntries
    let values = FilesValues(
      branch: branch,
      currentPath: currentPath,
      entries: filtered.map { FileEntryRowValue.from($0, isSelected: $0.path == selectedPath) },
      isLoading: isLoading,
      error: error
    )
    let actions = FilesActions(
      openFolder: { path in
        searchQuery = ""
        currentPath = path
      },
      openFile: { path in onOpenFile(path) },
      navigateUp: {
        if let parent = FilesValues.parentPath(of: currentPath) {
          searchQuery = ""
          currentPath = parent
        }
      },
      refresh: { await loadDirectory(path: currentPath) }
    )

    FilesScreen(searchQuery: $searchQuery, values: values, actions: actions)
      .task(id: currentPath) {
        await loadDirectory(path: currentPath)
      }
      .task(id: projectID) {
        if let repo = try? await gateway.repository(of: projectID) {
          branch = repo.branch
        }
      }
  }

  private var filteredEntries: [ProjectFile] {
    let sorted = FilesValues.sortEntries(rawFiles)
    let needle = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !needle.isEmpty else { return sorted }
    return sorted.filter {
      $0.name.lowercased().contains(needle) || $0.path.lowercased().contains(needle)
    }
  }

  private func loadDirectory(path: String) async {
    isLoading = true
    error = nil
    defer { isLoading = false }
    do {
      let page = try await gateway.files(in: projectID, at: path, after: nil)
      rawFiles = page.items
    } catch {
      self.error = error.localizedDescription
    }
  }
}

/// Coordinator that reads a single file via ``ProjectFilesGateway`` and renders ``FileViewerScreen``.
struct FileViewerCoordinator: View {
  let gateway: any ProjectFilesGateway
  let projectID: String
  let filePath: String?
  var branch: String? = nil
  var onBack: (() -> Void)? = nil

  @State private var code: CodeDocument?
  @State private var isBinary = false
  @State private var isMissing = false
  @State private var isLoading = false
  @State private var error: String?
  @State private var reloadToken = 0

  var body: some View {
    let values: FileViewerValues? = filePath.map { path in
      FileViewerValues(
        path: path,
        branch: branch,
        lineCount: code?.whole.count ?? 0,
        isBinary: isBinary,
        isMissing: isMissing,
        isLoading: isLoading,
        error: error
      )
    }
    let actions = FileViewerActions(
      back: onBack,
      retry: { reloadToken += 1 }
    )

    FileViewerScreen(values: values, code: $code, actions: actions)
      .task(id: "\(filePath ?? ""):\(reloadToken)") {
        await loadFile()
      }
  }

  private func loadFile() async {
    guard let filePath else {
      code = nil
      isBinary = false
      isMissing = false
      error = nil
      return
    }
    isLoading = true
    error = nil
    isBinary = false
    isMissing = false
    defer { isLoading = false }

    do {
      let part = try await gateway.read(filePath, in: projectID, from: 0)
      switch part {
      case .bytes(let data, _, _):
        let text = String(decoding: data, as: UTF8.self)
        code = await CodeDocument.file(text, path: filePath)
      case .binary:
        code = nil
        isBinary = true
      case .missing:
        code = nil
        isMissing = true
      }
    } catch {
      self.error = error.localizedDescription
    }
  }
}
