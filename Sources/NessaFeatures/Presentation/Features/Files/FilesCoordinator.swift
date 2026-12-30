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
