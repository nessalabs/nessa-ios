import SwiftUI

/// Settings and the pages under it: compact grouped cards of single-line rows, thin
/// monochrome symbols, a quiet value and chevron on the trailing edge.
public enum SettingsStyle {
  /// The page's own large title, set in the content rather than the bar.
  public static let largeTitle = Font.system(.largeTitle, weight: .bold)
  public static let largeTitleTracking: CGFloat = -0.6
  public static let largeTitleTop: CGFloat = NessaSpacing.xs
  public static let largeTitleBottom: CGFloat = 14
  /// The page's side gutter, and the title's extra inset past it.
  public static let gutter: CGFloat = 16
  public static let titleInset: CGFloat = 6
  /// The gap between two cards.
  public static let groupGap: CGFloat = 22

  /// The card: a translucent graphite surface with a faint white rim.
  public static let cardFill = Color(hex: 0x1C1C1E, opacity: 0.72)
  public static let cardRim = Color.white.opacity(0.06)
  public static let cardRimWidth: CGFloat = 1
  public static let cardRadius: CGFloat = 20
  /// A row under a finger.
  public static let rowPressed = Color.white.opacity(0.06)

  /// One row: a single line at a control's height.
  public static let rowHeight: CGFloat = 44
  public static let rowHorizontal: CGFloat = 16
  public static let rowVertical: CGFloat = 11
  public static let rowGap: CGFloat = 14
  public static let rowTitle = Font.system(.callout)
  public static let rowTitleTracking: CGFloat = -0.2
  public static let rowValue = Font.system(.subheadline)
  public static let rowValueMono = Font.system(.footnote, design: .monospaced)
  public static let valueGap: CGFloat = 7
  /// The row's leading symbol: thin, monochrome, in a fixed slot so titles line up.
  public static let symbol = Font.system(size: 18, weight: .light)
  public static let symbolSlot: CGFloat = 24
  public static let symbolInk = Color(hex: 0xD6D6DA)
  public static let valueInk = Color(hex: 0x8A8A8F)
  public static let chevron = Font.system(size: 13, weight: .semibold)
  public static let chevronInk = Color(hex: 0x4A4A4E)
  public static let chevronGap: CGFloat = 4
  /// The hairline between rows, starting under the title rather than the symbol.
  public static let divider = Color.white.opacity(0.09)
  public static let dividerHeight: CGFloat = 0.5
  public static var dividerInset: CGFloat { rowHorizontal + symbolSlot + rowGap }
  public static var plainDividerInset: CGFloat { rowHorizontal }

  /// The account row: a disc, a name and a line under it.
  public static let identityDisc: CGFloat = 38
  public static let identityHorizontal: CGFloat = 14
  public static let identityVertical: CGFloat = 10
  public static let identityGap: CGFloat = 12
  public static let identityName = Font.system(.callout, weight: .semibold)
  public static let identityDetail = Font.system(.footnote)
  public static let identityLineGap: CGFloat = 2
  public static var identityDividerInset: CGFloat {
    identityHorizontal + identityDisc + identityGap
  }

  /// The account page's header: a larger disc over the name and email.
  public static let profileDisc: CGFloat = 76
  public static let profileGap: CGFloat = 10
  public static let profileName = Font.system(.title3, weight: .semibold)
  public static let profileDetail = Font.system(.footnote)
  public static let profileBottom: CGFloat = 26

  /// A section's label over its card.
  public static let sectionHeader = Font.system(.caption, weight: .semibold)
  public static let sectionHeaderTracking: CGFloat = 0.6
  public static let sectionHeaderInk = Color(hex: 0x6E6E73)
  public static let sectionHeaderInset: CGFloat = 18
  public static let sectionHeaderGap: CGFloat = 8

  /// The graphite disc behind a monogram or a symbol.
  public static let discGradient: [Color] = [
    Color(hex: 0x3A3F4B), Color(hex: 0x1D2027), Color(hex: 0x4B4F5A), Color(hex: 0x24272E),
    Color(hex: 0x3A3F4B),
  ]
  public static let discGradientAngle: Double = 210
  public static let discInk = Color(hex: 0xE9E9EA)
  public static let discRim = Color.white.opacity(0.10)
  public static let discRimWidth: CGFloat = 1
  public static let discSheen = Color.white.opacity(0.18)
  public static let discMonogramScale: CGFloat = 0.42
  public static let discSymbolScale: CGFloat = 0.42
  public static let discShadow = Color.black.opacity(0.6)
  public static let discShadowRadius: CGFloat = 15
  public static let discShadowY: CGFloat = 10

  /// The presence dot beside a device's status.
  public static let presenceDot: CGFloat = 6
  public static let presenceOn = Color(hex: 0x32D74B)
  public static let presenceGlow = Color(hex: 0x32D74B, opacity: 0.6)
  public static let presenceGlowRadius: CGFloat = 4
  public static let presenceOff = Color(hex: 0x545458)
  public static let presenceWaiting = NessaColor.warning
  public static let presenceError = NessaColor.destructive
}
