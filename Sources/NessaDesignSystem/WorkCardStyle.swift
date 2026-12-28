import SwiftUI

/// The card of working chats on the Lock Screen and in the Dynamic Island.
public enum WorkCardStyle {
  public static let ground = Color(hex: 0x1B2127)
  public static let title = Font.system(.subheadline, weight: .semibold)
  public static let words = Font.system(.footnote)
  public static let time = Font.system(.subheadline).monospacedDigit()
  /// Holds an hour's worth of clock; a running time takes all the width it is offered.
  public static let timeWidth: CGFloat = 60
  public static let tile: CGFloat = 32
  public static let islandTile: CGFloat = 20
  public static let islandTimeWidth: CGFloat = 44
  /// The Lock Screen cuts a card off at 160 points, whatever the text size.
  public static let largestText = DynamicTypeSize.accessibility2
}
