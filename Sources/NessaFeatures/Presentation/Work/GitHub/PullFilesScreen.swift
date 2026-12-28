import NessaDesignSystem
import SwiftUI

/// A pull request’s changed files.
struct PullFilesScreen: View {
  let context: WorkContext
  let item: GitHubItem
  @State private var model: PullModel

  init(context: WorkContext, item: GitHubItem) {
    self.context = context
    self.item = item
    _model = State(initialValue: PullModel(context: context, item: item))
  }

  var body: some View {
    WorkScreen(title: "Files changed", detail: model.detail.value?.pull.title) {
      LoadedView(state: model.files, retry: { Task { await model.loadFiles() } }) { files in
        if files.isEmpty {
          WorkNotice("No files changed")
        } else {
          list(files)
        }
      }
    }
    .task(id: context.store.connected) { await model.loadFiles() }
  }

  private func list(_ files: [GitHubPullFile]) -> some View {
    ScrollView {
      LazyVStack(spacing: 0) {
        ForEach(files) { file in
          let place = ProjectPlace.pullFile(item, path: file.path)
          let name = FileName(file.path)
          Button { context.open(place) } label: {
            HStack(spacing: 0) {
              WorkRow(name.name, detail: name.folder) {
                NessaIcon(.file, size: WorkStyle.rowIcon)
              }
              WorkCounts(additions: file.additions, deletions: file.deletions)
                .padding(.trailing, WorkStyle.rowInset)
            }
            .background(
              context.shown == place ? WorkStyle.chosenFill : .clear,
              in: RoundedRectangle(cornerRadius: WorkStyle.rowRadius, style: .continuous))
          }
          .buttonStyle(.nessaPress)
          .accessibilityAddTraits(context.shown == place ? .isSelected : [])
        }
        if let reason = model.restFailure {
          GitHubRetryLine(reason: reason) { await model.loadFiles() }
            .padding(.horizontal, WorkStyle.rowInset)
        } else if !model.filesWhole {
          ProgressView().tint(WorkStyle.quietInk).frame(minHeight: GitHubStyle.lineHeight)
        }
      }
      .padding(.horizontal, NessaSpacing.xs)
      .padding(.bottom, NessaSpacing.md)
    }
    .messagesScrollEdges()
  }
}
