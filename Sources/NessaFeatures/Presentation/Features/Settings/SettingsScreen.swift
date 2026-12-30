import NessaDesignSystem
import SwiftUI

/// The list of settings pages: alone on a phone, the list column on an opened Duo with the
/// chosen page beside it.
struct SettingsScreen: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.nessaScreenPlacement) private var placement

  let overview: SettingsOverviewValue
  let onSelect: (SettingsPlace) -> Void

  var body: some View {
    NessaScreenFrame("Settings", isTabTitle: true) { sectionList }
  }

  private var sectionList: some View {
    ScrollView {
      VStack(spacing: NessaSpacing.rowGap) {
        ForEach(overview.rows) { row in
          Button {
            onSelect(row.section)
          } label: {
            NessaListRow(
              title: row.title,
              detail: row.detail,
              isSelected: row.isSelected
            ) {
              NessaIcon(row.icon, size: NessaIconStyle.mark)
                .foregroundStyle(row.isSelected ? NessaColor.ink : NessaColor.quietInk)
                .frame(width: SettingsStyle.sectionDisc, height: SettingsStyle.sectionDisc)
                .background(NessaColor.control, in: Circle())
            } trailing: {
              HStack(spacing: NessaSpacing.xs) {
                if let trailing = row.trailingText, !trailing.isEmpty {
                  Text(trailing)
                    .nessaFont(.secondLine)
                    .foregroundStyle(NessaColor.quietInk)
                }
                if placement == .alone {
                  NessaIcon(.chevronRight, size: NessaIconStyle.chevron)
                    .foregroundStyle(NessaColor.quietInk)
                }
              }
            }
          }
          .buttonStyle(.nessaPress)
        }
      }
      .padding(.horizontal, metrics.pageMargin)
      .padding(.top, NessaSpacing.xs)
      .padding(.bottom, NessaSpacing.xl)
    }
  }
}

// MARK: - Previews

private struct SettingsScreenPreview: View {
  @State private var selected: SettingsPlace? = nil

  var body: some View {
    SettingsScreen(
      overview: SettingsOverviewValue.build(
        accountSummary: "you@example.com",
        devicesSummary: "Mac Studio",
        alertsSummary: "On",
        appearance: .system,
        archivedCount: 4,
        selectedSection: selected
      )
    ) { selected = $0 }
  }
}

#Preview("SettingsScreen Phone — Dark") {
  SettingsScreenPreview()
    .preferredColorScheme(.dark)
}

#Preview("SettingsScreen List column — Light") {
  SettingsScreenPreview()
    .environment(\.nessaScreenPlacement, .list)
    .environment(\.nessaMetrics, .duo)
    .preferredColorScheme(.light)
}
