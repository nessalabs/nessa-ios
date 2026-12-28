import NessaDesignSystem
import SwiftUI

/// Chats handed to this person, and by them.
struct HandoffsPage: View {
  let context: ProjectPageContext

  var body: some View {
    WorkList(context: context, empty: "No handoffs yet") {
      guard let port = context.place.work.handoffs else { throw WorkRefusal.notOffered }
      return try await port.handoffs()
    } place: { item in
      .handoff(item.id)
    } row: { item in
      WorkRow(item.title, detail: item.person) {
        NessaIcon(.handoff, size: WorkStyle.rowIcon)
      }
    }
  }
}
