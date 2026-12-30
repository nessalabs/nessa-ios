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
  /// The computer was away since `page` was read, so its files may have changed.
  @State private var stale = false

  init(context: ProjectPageContext) {
    self.context = context
    _search = State(
      initialValue: FileSearch(
        port: context.place.work.files, project: context.project.channelId))
  }

  private struct Reading: Hashable {
    let folder: String
    let connected: Bool
    let stale: Bool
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
        refresh: {
          await read()
          await readBranch()
        })
    ) {
      FileResultsView(model: search, shown: shown, open: open)
    }
    .onChange(of: context.place.store.connected) { _, connected in if connected { stale = true } }
    .task(
      id: Reading(folder: folder, connected: context.place.store.connected, stale: stale)
    ) {
      // Coming back to a list that is there leaves it as it was.
      let away = stale && context.place.store.connected
      if page.items.isEmpty || error != nil || away { await read() }
    }
    .task(id: context.place.store.connected) { await readBranch() }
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

  /// The branch the files are on; the last one known stays where the computer can't be asked.
  private func readBranch() async {
    guard let port = context.place.work.files,
      let repository = try? await port.repository(of: context.project.channelId)
    else { return }
    branch = repository.branch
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
        stale = false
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
