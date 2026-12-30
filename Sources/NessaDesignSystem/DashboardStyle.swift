import SwiftUI

/// A dashboard read on a phone: large numbers over quiet names, and charts on the ground itself,
/// with no cards around them.
public enum DashboardStyle {
  public static let summary = Font.system(.subheadline)
  public static let number = Font.system(.title, weight: .semibold).monospacedDigit()
  public static let whole = Font.system(.callout).monospacedDigit()
  public static let caption = Font.system(.footnote)
  public static let heading = Font.system(.callout, weight: .semibold)
  public static let row = Font.system(.subheadline)
  public static let rowNumber = Font.system(.subheadline).monospacedDigit()

  public static let blockGap: CGFloat = 30
  public static let partGap: CGFloat = NessaSpacing.sm
  public static let columnGap: CGFloat = 20
  /// The narrowest a number's own column gets before there is one column less.
  public static let numberWidth: CGFloat = 132
  public static let largeNumberWidth: CGFloat = 260
  /// Two blocks stand beside each other from this width on.
  public static let splitWidth: CGFloat = 520

  /// One quantity is always the first; what it is compared with is the gray after it.
  public static let inks: [Color] = [
    NessaColor.accentInk, NessaColor.quietInk, NessaColor.added,
    NessaColor.dynamic(dark: 0xE0A34A, light: 0xB87503),
    Color(hex: 0xCB6846), Color(hex: 0x9B7BD4),
  ]
  public static func ink(_ index: Int) -> Color { inks[index % inks.count] }
  public static let restInk = inks[1]
  public static let track = NessaColor.surface

  public static let chart: CGFloat = 160
  public static let donut: CGFloat = 148
  /// The hole's share of a donut.
  public static let donutHole = 0.74
  public static let barRadius: CGFloat = 3
  public static let meter: CGFloat = 6
  public static let swatch: CGFloat = 9
  public static let swatchRadius: CGFloat = 2.5
  public static let rowHeight: CGFloat = NessaSpacing.minTapTarget
}

/// How much of a whole something is, as a thin bar.
public struct DashboardMeter: View {
  private let share: Double
  private let ink: Color
  public init(_ share: Double, ink: Color = DashboardStyle.inks[0]) {
    self.share = min(max(share, 0), 1)
    self.ink = ink
  }
  public var body: some View {
    Capsule().fill(DashboardStyle.track)
      .overlay(alignment: .leading) {
        GeometryReader { space in
          Capsule().fill(ink)
            .frame(width: share == 0 ? 0 : max(space.size.width * share, DashboardStyle.meter))
        }
      }
      .frame(height: DashboardStyle.meter)
      .accessibilityHidden(true)
  }
}

/// The small square that ties a name to its color in a chart.
public struct DashboardSwatch: View {
  private let ink: Color
  public init(_ ink: Color) { self.ink = ink }
  public var body: some View {
    RoundedRectangle(cornerRadius: DashboardStyle.swatchRadius, style: .continuous)
      .fill(ink)
      .frame(width: DashboardStyle.swatch, height: DashboardStyle.swatch)
      .accessibilityHidden(true)
  }
}
