import NessaDesignSystem
import SwiftUI

/// A project’s files: its folders as a tree, a search over names and text, and the branch.
struct FilesPage: View {
  let context: ProjectPageContext

  var body: some View {
    WorkList(context: context, empty: "No files here") {
      guard let port = context.place.work.files else { throw WorkRefusal.notOffered }
      return try await port.files(in: context.project.channelId, at: "", after: nil).items
    } place: { item in
      .file(project: context.project.channelId, path: item.path)
    } row: { item in
      WorkRow(item.name) {
        NessaIcon(item.kind == .folder ? .folder : .file, size: WorkStyle.rowIcon)
      }
    }
  }
}
