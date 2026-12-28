import NessaDesignSystem
import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// Which of the things that happen in chats the phone tells about.
struct WorkAlertsView: View {
  let alerts: WorkAlertsModel
  @Environment(\.openURL) private var openURL

  var body: some View {
    SettingsPage(title: "Alerts") {
      switch alerts.permission {
      case .undecided:
        NessaSettingsCard {
          NessaSettingsRow("Turn on alerts", symbol: "bell") {
            Task { await alerts.askPermission() }
          }
        }
      case .denied:
        NessaSettingsCard {
          NessaSettingsRow("Allow alerts in Settings", symbol: "bell.slash", action: openSettings)
        }
      case .allowed:
        EmptyView()
      }
      NessaSettingsCard {
        ForEach(WorkAlert.Kind.allCases, id: \.self) { kind in
          if kind != WorkAlert.Kind.allCases.first {
            NessaSettingsDivider(inset: SettingsStyle.plainDividerInset)
          }
          let on = alerts.kinds.contains(kind)
          NessaSettingsCheckRow(kind.title, checked: on) { alerts.set(kind, !on) }
        }
      }
      .disabled(alerts.permission == .denied)
      SettingsNote("Alerts come while Nessa is open, and for a moment after you leave it.")
    }
    .task { await alerts.readPermission() }
  }

  private func openSettings() {
    #if os(iOS)
      if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
    #endif
  }
}

extension WorkAlert.Kind {
  fileprivate var title: String {
    switch self {
    case .needsYou: "A chat needs your answer"
    case .finished: "A chat finished"
    case .failed: "A chat stopped with an error"
    case .handoff: "Someone hands you a chat"
    }
  }
}
