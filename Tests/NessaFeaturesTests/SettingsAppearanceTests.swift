import SwiftUI
import Testing

@testable import NessaFeatures

struct SettingsAppearanceTests {
  @Test func appearanceMapsToExpectedColorScheme() {
    #expect(NessaAppearance.system.colorScheme == nil)
    #expect(NessaAppearance.light.colorScheme == .light)
    #expect(NessaAppearance.dark.colorScheme == .dark)
  }

  @Test func appearanceRoundTripsRawValuesForPersistence() {
    #expect(NessaAppearance.storageKey == "nessaAppearance")
    for mode in NessaAppearance.allCases {
      #expect(NessaAppearance(rawValue: mode.rawValue) == mode)
    }
    #expect(NessaAppearance(rawValue: "unknown") == nil)
  }

  @Test func settingsContainsOnlyTheSixSupportedSections() {
    #expect(
      SettingsSection.allCases == [
        .account,
        .devices,
        .alerts,
        .appearance,
        .archivedChats,
        .about,
      ]
    )
    #expect(SettingsSection.allCases.count == 6)
  }

  @Test func settingsOverviewPopulatesSummariesAndSelection() {
    let overview = SettingsOverviewValue.build(
      accountSummary: "Saurav",
      devicesSummary: "Mac Studio",
      alertsSummary: "Enabled",
      appearance: .light,
      archivedCount: 3,
      selectedSection: .appearance
    )

    #expect(overview.rows.count == 6)
    #expect(overview.rows[0].detail == "Saurav")
    #expect(overview.rows[1].detail == "Mac Studio")
    #expect(overview.rows[2].detail == "Enabled")
    #expect(overview.rows[3].trailingText == "Light")
    #expect(overview.rows[3].isSelected)
    #expect(overview.rows[4].trailingText == "3")
    #expect(!overview.rows[4].isSelected)
    #expect(overview.rows[5].title == "About")
  }
}
