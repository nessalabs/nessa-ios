import SwiftUI

/// A terminal on the phone: its output in small monospaced rows, and the keys and the message
/// box that type into it.
public enum TerminalStyle {
  public static let font = NessaType.mono
  public static let commandFont = Font.system(.subheadline, design: .monospaced)
  /// Larger than this a row no longer holds a word.
  public static let largestText = DynamicTypeSize.accessibility2
  /// Added above and below a row, and between the lines of a wrapped one.
  public static let rowPadding: CGFloat = 2.75
  public static let horizontal: CGFloat = NessaSpacing.pageMargin
  public static let top: CGFloat = NessaSpacing.sm
  public static let bottom: CGFloat = NessaSpacing.sm
  public static let ink = NessaColor.ink
  public static let ground = NessaColor.ground
  public static let faintOpacity = 0.6
  /// How near its end the output counts as followed.
  public static let followDistance: CGFloat = 40
  public static let keyIcon = Font.system(size: 19, weight: .regular)
  public static let keyHeight: CGFloat = NessaSpacing.minTapTarget
  public static let keyInk = NessaColor.quietInk
  public static let chosenKeyInk = NessaColor.accentInk
  public static let pastIcon = Font.system(size: 17, weight: .regular)

  /// Black or white, whichever is read better on a color that doesn't follow the appearance.
  public static func ink(onRed red: UInt8, green: UInt8, blue: UInt8) -> Color {
    let light = 0.299 * Double(red) + 0.587 * Double(green) + 0.114 * Double(blue)
    return light > 140 ? .black : .white
  }
  /// A color for words that have no ground of their own.
  public static func wordInk(red: UInt8, green: UInt8, blue: UInt8) -> Color {
    NessaColor.words(red: red, green: green, blue: blue)
  }
  public static func color(red: UInt8, green: UInt8, blue: UInt8) -> Color {
    Color(
      .sRGB, red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
  }
}
