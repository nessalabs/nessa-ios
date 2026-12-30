import NessaDesignSystem
import SwiftUI

/// Pure drawing Settings screen laid out desktop-style:
/// - On narrow windows (phone / closed Duo): renders the 6 settings rows in `NessaScreenFrame`.
/// - On wide windows (Duo): renders a full-window split layout with the 6-item sidebar list on
///   the left and the active settings detail page on the right.
struct SettingsScreen<Detail: View>: View {
  @Environment(\.nessaMetrics) private var metrics

  let overview: SettingsOverviewValue
  let isSplitLayout: Bool
  var onBack: (() -> Void)? = nil
  let onSelect: (SettingsSection) -> Void
  @ViewBuilder let detail: Detail

  var body: some View {
    if isSplitLayout {
      HStack(spacing: 0) {
        NessaScreenFrame("Settings", back: onBack) {
          sectionList
        }
        .frame(width: NessaWorkspaceLayout.listWidth)

        Rectangle()
          .fill(NessaColor.hairline)
          .frame(width: NessaWorkspaceLayout.dividerWidth)
          .ignoresSafeArea()
          .accessibilityHidden(true)

        detail
          .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
      }
      .background(NessaColor.ground.ignoresSafeArea())
    } else {
      NessaScreenFrame("Settings", back: onBack) {
        sectionList
      }
    }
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
              NessaIcon(row.icon, size: 18)
                .foregroundStyle(row.isSelected ? NessaColor.ink : NessaColor.quietInk)
                .frame(width: 28, height: 28)
                .background(NessaColor.control, in: Circle())
            } trailing: {
              HStack(spacing: NessaSpacing.xs) {
                if let trailing = row.trailingText, !trailing.isEmpty {
                  Text(trailing)
                    .nessaFont(.secondLine)
                    .foregroundStyle(NessaColor.quietInk)
                }
                if !isSplitLayout {
                  NessaIcon(.chevronRight, size: 14)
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

extension SettingsScreen where Detail == EmptyView {
  init(
    overview: SettingsOverviewValue,
    isSplitLayout: Bool = false,
    onBack: (() -> Void)? = nil,
    onSelect: @escaping (SettingsSection) -> Void
  ) {
    self.init(
      overview: overview,
      isSplitLayout: isSplitLayout,
      onBack: onBack,
      onSelect: onSelect
    ) { EmptyView() }
  }
}

// MARK: - Previews

private struct SettingsScreenPreview: View {
  @State private var selected: SettingsSection = .appearance
  @State private var appearance: NessaAppearance = .system
  let split: Bool

  var body: some View {
    let overview = SettingsOverviewValue.build(
      accountSummary: "saurav@nessa.dev",
      devicesSummary: "Mac Studio",
      alertsSummary: "On",
      appearance: appearance,
      archivedCount: 4,
      selectedSection: split ? selected : nil
    )

    SettingsScreen(
      overview: overview,
      isSplitLayout: split,
      onBack: {},
      onSelect: { selected = $0 }
    ) {
      AppearanceScreen(appearance: $appearance)
    }
  }
}

#Preview("SettingsScreen Phone — Dark") {
  SettingsScreenPreview(split: false)
    .preferredColorScheme(.dark)
}

#Preview("SettingsScreen Phone — Light") {
  SettingsScreenPreview(split: false)
    .preferredColorScheme(.light)
}

#Preview("SettingsScreen Duo Split — Dark") {
  SettingsScreenPreview(split: true)
    .environment(\.nessaMetrics, .duo)
    .preferredColorScheme(.dark)
}
