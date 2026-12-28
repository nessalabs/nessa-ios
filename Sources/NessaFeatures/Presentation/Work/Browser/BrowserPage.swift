import NessaDesignSystem
import SwiftUI

/// Pages open and visited on the computer.
struct BrowserPage: View {
  let context: ProjectPageContext

  var body: some View {
    WorkList(context: context, empty: "No pages yet") {
      guard let port = context.place.work.browser else { throw WorkRefusal.notOffered }
      return try await port.pages(of: context.project.channelId)
    } place: { item in
      .page(project: context.project.channelId, address: item.address)
    } row: { item in
      WorkRow(item.title, detail: item.address) {
        NessaIcon(.site, size: WorkStyle.rowIcon)
      }
    }
  }
}
