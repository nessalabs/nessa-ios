import NessaDesignSystem
import SwiftUI

/// One file a pull request changes.
struct PullFileScreen: View {
  let context: WorkContext
  let item: GitHubItem
  let path: String
  @State private var model: PullModel
  @State private var code: CodeDocument?

  init(context: WorkContext, item: GitHubItem, path: String) {
    self.context = context
    self.item = item
    self.path = path
    _model = State(initialValue: PullModel(context: context, item: item))
  }

  var body: some View {
    WorkScreen(title: FileName(path).name, detail: place, actions: actions) {
      LoadedView(state: model.files, retry: { Task { await model.loadFiles() } }) { _ in
        if let file {
          if file.patch == nil {
            WorkNotice("GitHub doesn’t show this file’s changes")
          } else if file.patch?.isEmpty == true, file.cut {
            WorkNotice("This file’s changes are too long to show here")
          } else if let code = Binding($code) {
            CodeLinesView(code: code) {
              EmptyView()
            } under: { line in
              if file.cut, line.id == code.wrappedValue.lines.last?.id { GitHubNote(GitHubCopy.cut) }
            }
          }
        } else if model.filesWhole {
          WorkNotice("This pull request doesn’t change this file any more")
        } else if let reason = model.restFailure {
          WorkNotice(reason, action: ("Try again", { Task { await model.loadFiles() } }))
        } else {
          ProgressView().tint(WorkStyle.quietInk)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
    }
    .task(id: context.store.connected) { await model.loadFiles() }
    .task(id: file) {
      guard let patch = file?.patch else { return code = nil }
      let made = await CodeDocument.patch(patch, path: path)
      if !Task.isCancelled { code = made }
    }
  }

  private var file: GitHubPullFile? { model.files.value?.first { $0.path == path } }
  private var index: Int? { model.files.value?.firstIndex { $0.path == path } }
  /// "2 of 6", once the number of files is known.
  private var place: String? {
    guard let index, model.filesWhole, let files = model.files.value else { return nil }
    return "\(index + 1) of \(files.count)"
  }

  private var actions: [NessaAction] {
    guard let files = model.files.value, files.count > 1, let index else { return [] }
    return [
      NessaAction("Previous file", icon: .chevronLeft, enabled: index > 0) {
        context.replace(.pullFile(item, path: files[index - 1].path))
      },
      NessaAction("Next file", icon: .chevronRight, enabled: index + 1 < files.count) {
        context.replace(.pullFile(item, path: files[index + 1].path))
      },
    ]
  }
}
