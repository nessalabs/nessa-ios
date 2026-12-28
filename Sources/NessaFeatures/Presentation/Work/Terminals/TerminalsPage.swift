import NessaDesignSystem
import SwiftUI

/// The project’s terminals, running and finished.
struct TerminalsPage: View {
  let context: ProjectPageContext

  var body: some View {
    WorkList(context: context, empty: "No terminals open") {
      guard let port = context.place.work.terminals else { throw WorkRefusal.notOffered }
      return try await port.terminals()
    } place: { item in
      .terminal(item.id)
    } row: { item in
      WorkRow(item.title, detail: item.runsOn) {
        NessaIcon(.terminal, size: WorkStyle.rowIcon)
      }
    }
  }
}
