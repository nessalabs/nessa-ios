import NessaDesignSystem
import SwiftUI

/// A project's files: one folder at a time, read part by part, and a search over the names and
/// the text of all of them.
struct FilesCoordinator: View {
  let context: ProjectPageContext

  @State private var search: FileSearch
  @State private var folder = ""
  @State private var branch: String?
  @State private var page = WorkPage<ProjectFile>(items: [])
  @State private var isLoading = true
  @State private var error: String?

  init(context: ProjectPageContext) {
    self.context = context
    _search = State(
      initialValue: FileSearch(
        port: context.place.work.files, project: context.project.channelId))
  }

  private struct Reading: Hashable {
    let folder: String
    let connected: Bool
  }

  var body: some View {
    @Bindable var search = search
    FilesScreen(
      searchQuery: $search.words,
      values: FilesValues(
        branch: branch, currentPath: folder,
        entries: FilesValues.sortEntries(page.items).map {
          FileEntryRowValue.from($0, isSelected: $0.path == shown)
        },
        hasMore: page.next != nil, isLoading: isLoading, error: error),
      actions: FilesActions(
        openFolder: go,
        openFile: { open($0, nil) },
        navigateUp: { go(to: FilesValues.parentPath(of: folder) ?? "") },
        readMore: { await read(after: page.next) },
        refresh: { await read() })
    ) {
      FileResultsView(model: search, shown: shown, open: open)
    }
    .task(id: Reading(folder: folder, connected: context.place.store.connected)) {
      // Coming back to a list that is there leaves it as it was.
      if page.items.isEmpty || error != nil { await read() }
    }
    .task(id: context.place.store.connected) {
      branch =
        (try? await context.place.work.files?.repository(of: context.project.channelId))?.branch
        ?? branch
    }
    .task(id: search.words) { await search.search() }
  }

  private func go(to next: String) {
    guard next != folder else { return }
    folder = next
    page = WorkPage(items: [])
    isLoading = true
    error = nil
  }

  /// The file open beside this list.
  private var shown: String? {
    if case .file(_, let path, _) = context.place.shown { return path }
    return nil
  }

  private func open(_ path: String, _ line: Int?) {
    context.place.open(.file(project: context.project.channelId, path: path, line: line))
  }

  private func read(after: String? = nil) async {
    guard let port = context.place.work.files else {
      isLoading = false
      error = WorkCopy.notOffered
      return
    }
    let asked = folder
    isLoading = true
    do {
      let read = try await port.files(in: context.project.channelId, at: asked, after: after)
      guard asked == folder, !Task.isCancelled else { return }
      if after == nil {
        page = read
      } else if after == page.next {
        let known = Set(page.items.map(\.path))
        page.items += read.items.filter { !known.contains($0.path) }
        page.next = read.next
      }
      error = nil
      isLoading = false
    } catch {
      guard asked == folder, !Task.isCancelled else { return }
      self.error = FileCopy.reason(error)
      isLoading = false
    }
  }
}
