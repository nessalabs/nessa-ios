import NessaDesignSystem
import SwiftUI

/// A project’s pull requests and issues.
struct GitHubPage: View {
  let context: ProjectPageContext

  var body: some View {
    WorkList(context: context, empty: "Nothing open on GitHub") {
      guard let port = context.place.work.github else { throw WorkRefusal.notOffered }
      return try await port.feed(of: context.project.channelId).pulls
    } place: { item in
      .pull(item.item, project: context.project.channelId)
    } row: { item in
      WorkRow(item.title, detail: "#\(item.item.number), \(item.branch)") {
        NessaIcon(.pull, size: WorkStyle.rowIcon)
      }
    }
  }
}
