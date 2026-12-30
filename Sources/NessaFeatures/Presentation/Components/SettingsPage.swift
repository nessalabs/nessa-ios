import NessaDesignSystem
import SwiftUI

/// One page under Settings: its cards with the settings gap between them.
struct SettingsPage<Content: View>: View {
  @Environment(\.nessaMetrics) private var metrics
  let title: String
  @ViewBuilder let content: Content

  var body: some View {
    NessaScreenFrame(title) {
      ScrollView {
        VStack(alignment: .leading, spacing: SettingsStyle.groupGap) { content }
          .padding(.horizontal, metrics.pageMargin)
          .padding(.top, NessaSpacing.sm)
          .padding(.bottom, NessaSpacing.xl)
      }
      .messagesScrollEdges()
    }
  }
}

/// A section of a settings page: its quiet label over one card.
struct SettingsSection<Content: View>: View {
  let header: String?
  @ViewBuilder let content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      if let header { NessaGroupTitle(header) }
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
      .nessaFont(.secondLine)
      .foregroundStyle(NessaColor.quietInk)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}
