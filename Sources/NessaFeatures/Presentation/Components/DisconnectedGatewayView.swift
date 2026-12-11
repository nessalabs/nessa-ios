import NessaDesignSystem
import SwiftUI

/// Shown when a pushed route points to a Mac that is no longer connected or was forgotten.
struct DisconnectedGatewayView: View {
  static let title = "This Mac isn't connected"
  static let message = "Reconnect it in Devices or go back to pick another chat."

  var body: some View {
    SettingsPage(title: Self.title) {
      SettingsSection(header: nil) {
        Text(Self.message)
          .font(MessagesStyle.body)
          .foregroundStyle(MessagesStyle.secondary)
          .padding(.horizontal, SettingsStyle.rowHorizontal)
          .padding(.vertical, SettingsStyle.rowVertical)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
  }
}

/// A pushed route's screen on the Mac that owns it, or `DisconnectedGatewayView` when that
/// Mac has gone.
struct GatewayRouteContent<Content: View>: View {
  let destination: GatewaysViewModel.Destination?
  @ViewBuilder let content: (GatewaysViewModel.Destination) -> Content

  var body: some View {
    if let destination {
      content(destination)
    } else {
      DisconnectedGatewayView()
    }
  }
}
