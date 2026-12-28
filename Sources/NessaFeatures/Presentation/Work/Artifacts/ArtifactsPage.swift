import NessaDesignSystem
import SwiftUI

/// What a project’s chats made.
struct ArtifactsPage: View {
  let context: ProjectPageContext

  var body: some View {
    WorkList(context: context, empty: "No artifacts yet") {
      guard let port = context.place.work.artifacts else { throw WorkRefusal.notOffered }
      return try await port.artifacts(
        in: context.project.channelId, kind: nil, sort: .newest, after: nil
      ).items
    } place: { item in
      .artifact(item.id)
    } row: { item in
      WorkRow(item.title, detail: item.chatTitle) {
        NessaIcon(.artifact, size: WorkStyle.rowIcon)
      }
    }
  }
}
