import SwiftUI

/// Issues and pull requests.
public enum GitHubStyle {
  public static let title = Font.system(.title2, weight: .bold)
  public static let mergedInk = NessaColor.dynamic(dark: 0xA78BFA, light: 0x7C3AED)
  public static let sectionGap: CGFloat = 18
  /// A check or a review: one line, tall enough to tap.
  public static let lineHeight: CGFloat = NessaSpacing.minTapTarget
  public static let lineIcon: CGFloat = 19
  public static let lineGap: CGFloat = 11
  public static let disclosure: CGFloat = 16
  public static let card: CGFloat = 52
  /// The blocks of a long description shown before it is opened.
  public static let openingBlocks = 4
  /// The field for a new issue's text.
  public static let writingHeight: CGFloat = 160
}
