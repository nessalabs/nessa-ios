import SwiftUI

/// A card behind another one, of which only the lower edge shows.
public enum NessaCardBehindStyle {
  public static let scale: CGFloat = 0.96
  public static let opacity = 0.6
}

/// Neutral surface card with `NessaColor.surface` ground, `nessaMetrics.cardRadius`
/// (or an explicit radius override), and no outline. The one that is open beside its list
/// stands on a stronger ground.
public struct NessaCard<Content: View>: View {
  @Environment(\.nessaMetrics) private var metrics

  private let cornerRadius: CGFloat?
  private let padding: CGFloat
  private let isSelected: Bool
  private let content: Content

  public init(
    cornerRadius: CGFloat? = nil,
    padding: CGFloat = NessaSpacing.cardPadding,
    isSelected: Bool = false,
    @ViewBuilder content: () -> Content
  ) {
    self.cornerRadius = cornerRadius
    self.padding = padding
    self.isSelected = isSelected
    self.content = content()
  }

  public var body: some View {
    let radius = cornerRadius ?? metrics.cardRadius

    content
      .padding(padding)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        isSelected ? NessaColor.control : NessaColor.surface,
        in: RoundedRectangle(cornerRadius: radius, style: .continuous)
      )
  }
}

// MARK: - Previews

private struct NessaCardPreview: View {
  @Environment(\.nessaMetrics) private var metrics

  var body: some View {
    VStack(spacing: NessaSpacing.md) {
      NessaCard {
        VStack(alignment: .leading, spacing: NessaSpacing.xs) {
          Text("Standard card")
            .nessaFont(.textSemibold)
            .foregroundStyle(NessaColor.ink)
          Text("Quiet gray ground, continuous corners, and no outline.")
            .nessaFont(.secondLine)
            .foregroundStyle(NessaColor.quietInk)
        }
      }

      NessaCard(cornerRadius: metrics.questionCardRadius) {
        VStack(alignment: .leading, spacing: NessaSpacing.xs) {
          Text("Question card radius")
            .nessaFont(.question)
            .foregroundStyle(NessaColor.ink)
          Text("Uses metrics.questionCardRadius when overridden.")
            .nessaFont(.secondLine)
            .foregroundStyle(NessaColor.quietInk)
        }
      }
    }
    .padding(NessaSpacing.lg)
    .background(NessaColor.ground)
  }
}

#Preview("Card — Dark") {
  NessaCardPreview()
    .preferredColorScheme(.dark)
}

#Preview("Card — Light") {
  NessaCardPreview()
    .preferredColorScheme(.light)
}

#Preview("Card — Accessibility XXL") {
  NessaCardPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}

#Preview("Card — Long Text") {
  NessaCard {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      Text("Migrate all design primitives to Swift 6 and verify dark, light, and accessibility layouts")
        .nessaFont(.textSemibold)
        .foregroundStyle(NessaColor.ink)
      Text("Every screen reads its metrics from the environment so narrow phones and open Duo windows stay aligned without branching on device names.")
        .nessaFont(.secondLine)
        .foregroundStyle(NessaColor.quietInk)
    }
  }
  .padding(NessaSpacing.lg)
  .background(NessaColor.ground)
  .preferredColorScheme(.dark)
}
