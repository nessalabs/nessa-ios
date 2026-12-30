import NessaDesignSystem
import SwiftUI

/// One page under Settings: its large title in the content, under a bar that shows only the
/// back button, then its cards with the settings gap between them.
struct SettingsPage<Content: View>: View {
  let title: String
  /// Shown in place of the large title, as the Account page's disc and name.
  var showsTitle = true
  @ViewBuilder let content: Content
  @Environment(\.nessaScreenPlacement) private var column

  var body: some View {
    if column == .alone {
      page
        .navigationTitle(title)
        .nessaInlineNavigationTitle()
        .toolbar {
          // The title is the page's own, in its content; the bar keeps only the back button.
          ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
        }
    } else {
      page.screenBar(title)
    }
  }

  private var page: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        if showsTitle, column == .alone { NessaSettingsLargeTitle(title) }
        VStack(alignment: .leading, spacing: SettingsStyle.groupGap) { content }
      }
      .padding(.horizontal, SettingsStyle.gutter)
      .padding(.bottom, NessaSpacing.xl)
    }
    .messagesScrollEdges()
    .foregroundStyle(MessagesStyle.foreground)
    .messagesAmbientGround()
  }
}

/// A section of a settings page: its quiet label over one card.
struct SettingsSection<Content: View>: View {
  let header: String?
  @ViewBuilder let content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let header { NessaSettingsSectionHeader(header) }
      NessaSettingsCard { content }
    }
  }
}

/// Why the account's devices are missing or old, and reading them again.
struct CloudListingNote: View {
  var cloud: NessaCloudViewModel
  @State private var reading = false
  var body: some View {
    if let failure = cloud.listingFailure {
      SettingsNote(NessaCloudViewModel.listingSentence(failure))
      NessaSettingsCard {
        NessaSettingsRow("Try Again", busy: reading) {
          reading = true
          Task {
            await cloud.refresh()
            reading = false
          }
        }
        .disabled(reading)
      }
    }
  }
}

/// A quiet sentence under a settings card.
struct SettingsNote: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View {
    Text(text)
      .font(SettingsStyle.identityDetail)
      .foregroundStyle(SettingsStyle.valueInk)
      .padding(.horizontal, SettingsStyle.sectionHeaderInset - SettingsStyle.gutter)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}
