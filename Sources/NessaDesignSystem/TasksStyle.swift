import SwiftUI

/// Tasks: quiet cards under the status they are in. Status and priority glyphs
/// carry the only colour; everything else is graphite ink on the ground.
public enum TasksStyle {
  // MARK: Glyph inks

  public static let backlogInk = NessaColor.quietInk
  public static let todoInk = NessaColor.quietInk
  public static let workingInk = Color(hex: 0xF2C94C)
  public static let reviewInk = Color(hex: 0x4CB782)
  public static let doneInk = Color(hex: 0x5E6AD2)
  public static let canceledInk = NessaColor.quietInk.opacity(0.7)
  /// The mark drawn on a filled glyph (the done check, the urgent bang).
  public static let glyphCutout = NessaColor.ground
  public static let urgentInk = Color(hex: 0xE5734A)
  public static let priorityOn = NessaColor.ink
  public static let priorityOff = NessaColor.control
  public static let crumbInk = NessaColor.quietInk
  public static let glyph: CGFloat = 14
  public static let glyphSmall: CGFloat = 12
  public static let glyphStroke: CGFloat = 1.5
  /// The empty circle of a task nobody has started.
  public static let unstartedStroke: CGFloat = 1.5

  // MARK: The list

  /// From the screen's side to a card's.
  public static let gutter: CGFloat = NessaSpacing.sm
  public static let cardHorizontal: CGFloat = 14
  public static let cardVertical: CGFloat = NessaSpacing.sm
  public static let cardGap: CGFloat = NessaSpacing.xs
  public static let cardSpacing: CGFloat = NessaSpacing.xs
  public static let cardRadius: CGFloat = NessaRadius.card
  public static let cardFill = NessaColor.surface
  public static let cardChosenFill = NessaColor.selected
  public static let cardTitle = Font.system(.callout, weight: .medium)
  public static let cardTitleInk = NessaColor.ink
  public static let cardFacts = Font.system(.footnote)
  public static let cardFactsInk = NessaColor.quietInk
  public static let trailingGap: CGFloat = NessaSpacing.xs
  public static let avatar: CGFloat = 18

  // MARK: Chips

  public static let chipHeight: CGFloat = 24
  public static let chipHorizontal: CGFloat = NessaSpacing.xs
  public static let chipGap: CGFloat = 5
  public static let chipSpacing: CGFloat = 6
  public static let chipRadius: CGFloat = 7
  public static let chip = Font.system(.caption)
  public static let chipInk = NessaColor.ink
  public static let chipFill = NessaColor.control
  public static let chipRim = NessaColor.hairline
  public static let chipRimWidth: CGFloat = 0.5
  public static let chipQuietInk = NessaColor.quietInk
  public static let chipQuietRim = NessaColor.hairline
  public static let chipDash: [CGFloat] = [2.5, 2]
}
