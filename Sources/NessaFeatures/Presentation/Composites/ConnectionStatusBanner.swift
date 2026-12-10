import NessaDesignSystem
import SwiftUI

/// Floating connection pill shown whenever an active link drops and is
/// reconnecting. After `MessagesStyle.reconnectPatience` seconds it upgrades
/// from "Reconnecting…" to a target-aware message with a "Try again" action.
struct ConnectionStatusBanner: View {
  var store: MessagesViewModel
  var desktop: LinkedDesktop?
  var organization: HostedOrganization?
  @State private var reconnectSlow = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let summary = ConnectionStatusSummary.resolve(
      store: store, desktop: desktop, organization: organization)
    let waiting = summary.waitingForLink
    Group {
      if waiting {
        pill(target: summary.targetName)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
    .animation(reduceMotion ? nil : NessaMotion.enter, value: waiting)
    .task(id: waiting) {
      reconnectSlow = false
      guard waiting else { return }
      try? await Task.sleep(for: .seconds(MessagesStyle.reconnectPatience))
      if !Task.isCancelled { reconnectSlow = true }
    }
  }

  private func pill(target: String) -> MessagesStatusPill {
    guard reconnectSlow else {
      return MessagesStatusPill("Reconnecting…", working: true)
    }
    let store = store
    let retry: () -> Void = { Task { await store.reconnectLinked() } }
    return MessagesStatusPill(
      "Can't reach \(target)", working: false, action: (title: "Try again", perform: retry))
  }
}
