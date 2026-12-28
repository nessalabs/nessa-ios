import NessaDesignSystem
import SwiftUI

/// A project’s files: its folders as a tree, a search over names and text, and the branch.
struct FilesPage: View {
  let context: ProjectPageContext
  @State private var model: FilesModel
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(context: ProjectPageContext) {
    self.context = context
    _model = State(
      initialValue: FilesModel(
        port: context.place.work.files, project: context.project.channelId))
  }

  var body: some View {
    Group {
      if model.searching {
        FileResultsView(model: model, shown: shown, open: open)
      } else {
        LoadedView(state: tree, retry: { Task { await model.refresh() } }) { rows in
          FileTreeView(
            rows: rows, shown: shown, open: { open($0, nil) },
            toggle: { folder in
              withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
                model.toggle(folder)
              }
            },
            more: { folder in
              Task { await model.read(folder, after: model.tree.next(of: folder)) }
            },
            refresh: model.refresh)
        }
      }
    }
    .messagesBar(edge: .top) {
      WorkField("Search files and code", text: $model.words)
        .padding(.horizontal, NessaSpacing.xs)
        .padding(.bottom, NessaSpacing.xs)
    }
    .toolbar { if context.active, let branch = model.branch { branchMenu(branch) } }
    .task(id: Reading(active: context.active, connected: context.place.store.connected)) {
      if context.active { await model.refresh() }
    }
    .task(id: model.words) { await model.search() }
  }

  private struct Reading: Equatable {
    let active: Bool
    let connected: Bool
  }

  private var tree: Loaded<[ProjectFileTree.Row]> {
    if model.tree.ready { return .ready(model.tree.rows) }
    return model.failure.map(Loaded.failed) ?? .loading
  }

  /// The file open beside this list.
  private var shown: String? {
    if case .file(_, let path, _) = context.place.shown { return path }
    return nil
  }

  private func open(_ path: String, _ line: Int?) {
    context.place.open(.file(project: context.project.channelId, path: path, line: line))
  }

  private func branchMenu(_ branch: String) -> some ToolbarContent {
    ToolbarItem(placement: .automatic) {
      Menu {
        Section(branch) {
          Button("Copy branch name", systemImage: "doc.on.doc") { MessageClipboard.copy(branch) }
        }
      } label: {
        NessaIcon(.branch, size: WorkStyle.rowIcon).foregroundStyle(WorkStyle.ink)
      }
      .buttonStyle(.nessaPress)
      .accessibilityLabel("Branch \(branch)")
    }
  }
}
