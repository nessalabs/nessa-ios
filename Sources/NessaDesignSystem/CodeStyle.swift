import SwiftUI

/// Code as every work screen draws it: small monospaced lines that wrap, numbers at the left
/// edge, and a changed or picked line told by its ground, its edge and its number.
public enum CodeStyle {
  public static let font = Font.system(.caption, design: .monospaced)
  /// Larger than this a line of code no longer holds a word.
  public static let largestText = DynamicTypeSize.accessibility2
  public static let linePadding: CGFloat = 2.5
  /// One digit's width at the default text size; the numbers' column scales with the text.
  public static let digitWidth: CGFloat = 7.3
  public static let numberTextStyle = Font.TextStyle.caption
  /// Files under a thousand lines all start their code at the same place.
  public static let fewestDigits = 3
  public static let edge: CGFloat = 3
  public static let numberGap: CGFloat = 9
  public static let trailing: CGFloat = 10
  public static let gapHeight: CGFloat = NessaSpacing.minTapTarget
  public static let ink = NessaColor.ink
  public static let numberInk = WorkStyle.faintInk
  public static let chosenInk = NessaColor.accentInk
  /// Under words that are looked for, over a chosen line's ground too.
  public static let foundFill = NessaColor.accent.opacity(0.45)
  public static let chosenNumberInk = Color(hex: 0x8CC3FF)
  public static let removedNumberInk = Color(hex: 0xFF8F8A)
  public static let keywordInk = Color(hex: 0x8AB4FF)
  public static let stringInk = Color(hex: 0xB7E08A)
  public static let numeralInk = Color(hex: 0xF2B27A)
  public static let callInk = Color(hex: 0x7FD1FF)
  public static let commentInk = WorkStyle.faintInk
}
