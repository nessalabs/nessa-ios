import SwiftUI

/// A terminal on the phone: its output in small monospaced rows, and the keys and the message
/// box that type into it.
public enum TerminalStyle {
  public static let font = Font.system(.footnote, design: .monospaced)
  public static let commandFont = Font.system(.subheadline, design: .monospaced)
  /// Larger than this a row no longer holds a word.
  public static let largestText = DynamicTypeSize.accessibility2
  /// Added above and below a row, and between the lines of a wrapped one.
  public static let rowPadding: CGFloat = 2.75
  public static let horizontal: CGFloat = 20
  public static let top: CGFloat = 12
  public static let bottom: CGFloat = NessaSpacing.sm
  public static let ink = NessaColor.foreground
  public static let ground = NessaColor.background
  public static let faintOpacity = 0.6
  /// How near its end the output counts as followed.
  public static let followDistance: CGFloat = 40
  public static let keyIcon = Font.system(size: 19, weight: .regular)
  public static let keyHeight: CGFloat = 44
  public static let keyInk = NessaColor.mutedForeground
  public static let chosenKeyInk = NessaColor.accentInk
  public static let pastIcon = Font.system(size: 17, weight: .regular)

  public static func color(red: UInt8, green: UInt8, blue: UInt8) -> Color {
    Color(
      .sRGB, red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
  }
}
