import NessaDesignSystem
import SwiftUI

/// Says that the link to the computer is missing, once it has been for a while (`LinkWait`), and
/// offers to try again when it stays away.
struct ConnectionStatusBanner: View {
  var store: MessagesViewModel
  var desktop: LinkedDesktop?
  var organization: HostedOrganization?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let summary = ConnectionStatusSummary.resolve(
      store: store, desktop: desktop, organization: organization)
    let shown = summary.waitingForLink && store.linkWait.stage != .brief
    Group {
      if shown {
        pill(target: summary.targetName)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
    .animation(reduceMotion ? nil : NessaMotion.enter, value: shown)
  }

  private func pill(target: String) -> MessagesStatusPill {
    guard store.linkWait.stage == .long else {
      return MessagesStatusPill("Reconnecting…", working: true)
    }
    let store = store
    let retry: () -> Void = { Task { await store.reconnectLinked() } }
    return MessagesStatusPill(
      "Can't reach \(target)", working: false, action: (title: "Try again", perform: retry))
  }
}
