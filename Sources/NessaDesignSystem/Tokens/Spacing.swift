import SwiftUI

/// Spacing tokens for Nessa layouts and components.
public enum NessaSpacing {
  // MARK: - Scale

  /// Between a line and the one that belongs to it.
  public static let hair: CGFloat = 2
  public static let xxs: CGFloat = 4
  public static let xs: CGFloat = 8
  public static let sm: CGFloat = 12
  public static let md: CGFloat = 16
  public static let lg: CGFloat = 22
  public static let xl: CGFloat = 32

  // MARK: - Semantic Defaults (Phone)

  /// Default horizontal margin of a screen on phone (use `metrics.pageMargin` in adaptive layouts).
  public static let pageMargin: CGFloat = 20
  /// Vertical space between groups on phone (use `metrics.groupGap` in adaptive layouts).
  public static let groupGap: CGFloat = 23
  /// Vertical gap between sibling rows inside a group.
  public static let rowGap: CGFloat = xs
  /// Internal padding of a standard card surface.
  public static let cardPadding: CGFloat = md
  /// Minimum interactive hit target dimension for touch controls.
  public static let minTapTarget: CGFloat = 44
}
