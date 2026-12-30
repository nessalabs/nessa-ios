import NessaDesignSystem
import SwiftUI

/// Pure drawing screen for choosing System, Light, or Dark appearance using
/// `NessaScreenFrame`, `NessaSegments`, and `NessaPropertyList`.
struct AppearanceScreen: View {
  @Environment(\.nessaMetrics) private var metrics

  @Binding var appearance: NessaAppearance
  var onBack: (() -> Void)? = nil

  var body: some View {
    NessaScreenFrame("Appearance", back: onBack) {
      ScrollView {
        VStack(alignment: .leading, spacing: metrics.groupGap) {
          VStack(alignment: .leading, spacing: NessaSpacing.xs) {
            NessaGroupTitle("Theme")
            NessaCard {
              VStack(alignment: .leading, spacing: NessaSpacing.sm) {
                NessaSegments(
                  options: NessaAppearance.allCases,
                  selection: $appearance,
                  title: \.title
                )

                Text(appearance.summary)
                  .nessaFont(.secondLine)
                  .foregroundStyle(NessaColor.quietInk)
              }
            }
          }

          VStack(alignment: .leading, spacing: NessaSpacing.xs) {
            NessaGroupTitle("Active setting")
            NessaPropertyList(
              items: [
                NessaPropertyItem(id: "mode", label: "Mode", value: appearance.title),
                NessaPropertyItem(
                  id: "follow-system",
                  label: "Follows system",
                  value: appearance == .system ? "On" : "Off"
                ),
              ]
            )
          }
        }
        .padding(.horizontal, metrics.pageMargin)
        .padding(.top, NessaSpacing.sm)
        .padding(.bottom, NessaSpacing.xl)
      }
    }
  }
}

// MARK: - Previews

private struct AppearanceScreenPreview: View {
  @State private var appearance: NessaAppearance = .system

  var body: some View {
    AppearanceScreen(appearance: $appearance, onBack: {})
  }
}

#Preview("AppearanceScreen — Dark") {
  AppearanceScreenPreview()
    .preferredColorScheme(.dark)
}

#Preview("AppearanceScreen — Light") {
  AppearanceScreenPreview()
    .preferredColorScheme(.light)
}
