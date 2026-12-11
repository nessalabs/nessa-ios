import Foundation
import NessaDesignSystem
import SwiftUI

/// The app's version and build, as the bundle names them.
struct AboutView: View {
  var body: some View {
    SettingsPage(title: "About") {
      NessaSettingsCard {
        NessaSettingsRow("Version", value: Self.info("CFBundleShortVersionString"))
        NessaSettingsDivider(inset: SettingsStyle.plainDividerInset)
        NessaSettingsRow("Build", value: Self.info("CFBundleVersion"))
      }
    }
  }

  private static func info(_ key: String) -> String {
    (Bundle.main.object(forInfoDictionaryKey: key) as? String) ?? "Unknown"
  }
}
