import SwiftUI

/// Tasks: quiet cards under the status they are in. Status and priority glyphs
/// carry the only colour; everything else is graphite ink on the ground.
public enum TasksStyle {
  // MARK: Glyph inks

  public static let backlogInk = Color(hex: 0x6A6A70)
  public static let todoInk = Color(hex: 0x8A8A90)
  public static let workingInk = Color(hex: 0xF2C94C)
  public static let reviewInk = Color(hex: 0x4CB782)
  public static let doneInk = NessaDocumentStyle.taskDoneInk
  public static let canceledInk = Color(hex: 0x6A6A70)
  /// The mark drawn on a filled glyph (the done check, the urgent bang).
  public static let glyphCutout = NessaColor.background
  public static let urgentInk = Color(hex: 0xE5734A)
  public static let priorityOn = Color(hex: 0xC4C4C9)
  public static let priorityOff = Color(hex: 0x3A3A3E)
  /// A label's dot.
  public static let labelInk = NessaDocumentStyle.taskDoneInk
  /// A project's mark beside its name.
  public static let projectMark: [Color] = [Color(hex: 0x6E78E6), Color(hex: 0x4B54B8)]
  public static let glyph: CGFloat = 14
  public static let glyphSmall: CGFloat = 12
  public static let glyphStroke: CGFloat = 1.5

  // MARK: The list

  /// From the screen's side to a card's.
  public static let gutter: CGFloat = 12
  public static let cardHorizontal: CGFloat = 14
  public static let cardVertical: CGFloat = 12
  /// A group's name stands over its cards' words.
  public static let headerInset = gutter + cardHorizontal
  public static let cardGap: CGFloat = 8
  public static let cardSpacing: CGFloat = 8
  public static let cardRadius: CGFloat = 18
  public static let cardFill = NessaColor.card
  public static let cardChosenFill = StepsStyle.chosenFill
  public static let cardTitle = Font.system(.callout, weight: .medium)
  public static let cardTitleInk = Color(hex: 0xECECEE)
  public static let cardFacts = Font.system(.footnote)
  public static let cardFactsInk = NessaColor.mutedForeground
  public static let trailingGap: CGFloat = 8
  public static let avatar: CGFloat = 18
  public static let groupTitle = Font.system(.caption, weight: .medium)
  public static let groupInk = Color(hex: 0x9A9AA0)
  public static let groupCountInk = Color(hex: 0x55555A)
  public static let groupTop: CGFloat = 18
  public static let groupBottom: CGFloat = 8
  /// A row still being made.
  public static let pendingOpacity: Double = 0.5

  // MARK: Tabs

  public static let tab = Font.system(.footnote)
  public static let tabCount = Font.system(.caption, weight: .medium)
  public static let tabInk = Color(hex: 0x7C7C82)
  public static let tabCountInk = Color(hex: 0x55555A)
  public static let tabGap: CGFloat = 18
  public static let tabCountGap: CGFloat = 4
  public static let tabVertical: CGFloat = 8
  public static let tabUnderline: CGFloat = 1.5
  public static let tabRule = Color.white.opacity(0.08)

  // MARK: Chips

  public static let chipHeight: CGFloat = 24
  public static let chipHorizontal: CGFloat = 8
  public static let chipGap: CGFloat = 5
  public static let chipSpacing: CGFloat = 6
  public static let chipRadius: CGFloat = 7
  public static let chip = Font.system(.caption)
  public static let chipInk = Color(hex: 0xCFCFD4)
  public static let chipFill = Color.white.opacity(0.055)
  public static let chipRim = Color.white.opacity(0.08)
  public static let chipRimWidth: CGFloat = 0.5
  public static let chipQuietInk = Color(hex: 0x6F6F75)
  public static let chipQuietRim = Color.white.opacity(0.14)
  public static let chipDash: [CGFloat] = [2.5, 2]
  public static let labelDot: CGFloat = 6
  /// The pill that picks a project in the new task sheet.
  public static let pickerHeight: CGFloat = 28

  // MARK: A task's page

  public static let title = Font.system(.title2, weight: .semibold)
  public static let titleTracking: CGFloat = -0.5
  public static let crumbInk = Color(hex: 0x7A7A80)
  public static let projectMarkSize: CGFloat = 12
  public static let projectMarkRadius: CGFloat = 3.5
  public static let property = Font.system(.subheadline)
  public static let propertyHeight: CGFloat = 40
  public static let propertyGap: CGFloat = 11
  public static let propertyMark: CGFloat = 20
  public static let propertyName: CGFloat = 74
  public static let propertyChevron: CGFloat = 16
  public static let linkHeight: CGFloat = 48
  /// The breathing room between the page's title, properties, description and activity.
  public static let detailTitleTop: CGFloat = NessaSpacing.md
  public static let detailTitleBottom: CGFloat = NessaSpacing.sm
  public static let detailDescriptionTop: CGFloat = NessaSpacing.lg + NessaSpacing.xxs
  public static let detailDividerTop: CGFloat = NessaSpacing.lg
  public static let detailActivityTop: CGFloat = NessaSpacing.lg
  public static let divider = Color.white.opacity(0.07)

  // MARK: Activity

  public static let event = Font.system(.caption)
  public static let eventInk = Color(hex: 0x66666C)
  public static let eventNameInk = Color(hex: 0xA1A1A7)
  public static let timeInk = Color(hex: 0x4A4A50)
  public static let eventVertical: CGFloat = 7
  public static let eventGlyphSlot: CGFloat = 18
  public static let commentName = Font.system(.footnote, weight: .semibold)
  public static let commentTime = Font.system(.caption)
  public static let agentTag = Font.system(.caption2)
  public static let agentTagInk = Color(hex: 0x8F97E8)
  public static let commentBody = Font.system(.subheadline)
  public static let commentInk = Color(hex: 0xD2D2D7)
  public static let commentLineSpacing: CGFloat = 4
  public static let commentIndent: CGFloat = 26
  public static let commentVertical: CGFloat = 12
  /// Between a comment's author line and its body.
  public static let commentBodyGap: CGFloat = 6
  /// Under the activity tabs, before the first entry.
  public static let activityHeaderBottom: CGFloat = NessaSpacing.sm
  public static let commentAvatar: CGFloat = 18
  public static let eventAvatar: CGFloat = 14

  // MARK: The comment bar and the sheet

  public static let composerHeight: CGFloat = 44
  public static let composerAvatar: CGFloat = 26
  public static let composerSend: CGFloat = 30
  public static let sheetTitle = Font.system(.title2, weight: .semibold)
  public static let sheetBody = Font.system(.subheadline)
  public static let sheetClose: CGFloat = 30
  public static let accessoryIcon: CGFloat = 18
  public static let accessoryHeight: CGFloat = 44
  public static let createHeight: CGFloat = 30
  public static let createFont = Font.system(.footnote, weight: .semibold)
}
