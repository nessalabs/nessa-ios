import SwiftUI

/// Tasks: quiet cards under the status they are in. Status and priority glyphs
/// carry the only colour; everything else is graphite ink on the ground.
public enum TasksStyle {
  // MARK: Glyph inks

  public static let backlogInk = NessaColor.quietInk
  public static let todoInk = NessaColor.quietInk
  public static let workingInk = Color(hex: 0xF2C94C)
  public static let reviewInk = Color(hex: 0x4CB782)
  public static let doneInk = NessaDocumentStyle.taskDoneInk
  public static let canceledInk = NessaColor.quietInk.opacity(0.7)
  /// The mark drawn on a filled glyph (the done check, the urgent bang).
  public static let glyphCutout = NessaColor.ground
  public static let urgentInk = Color(hex: 0xE5734A)
  public static let priorityOn = NessaColor.ink
  public static let priorityOff = NessaColor.control
  /// A label's dot.
  public static let labelInk = NessaDocumentStyle.taskDoneInk
  /// A project's mark beside its name.
  public static let projectMark: [Color] = [Color(hex: 0x6E78E6), Color(hex: 0x4B54B8)]
  public static let glyph: CGFloat = 14
  public static let glyphSmall: CGFloat = 12
  public static let glyphStroke: CGFloat = 1.5

  // MARK: The list

  /// From the screen's side to a card's.
  public static let gutter: CGFloat = NessaSpacing.sm
  public static let cardHorizontal: CGFloat = 14
  public static let cardVertical: CGFloat = NessaSpacing.sm
  /// A group's name stands over its cards' words.
  public static let headerInset = gutter + cardHorizontal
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
  public static let groupTitle = Font.system(.caption, weight: .medium)
  public static let groupInk = NessaColor.quietInk
  public static let groupCountInk = NessaColor.quietInk.opacity(0.7)
  public static let groupTop: CGFloat = 18
  public static let groupBottom: CGFloat = NessaSpacing.xs
  /// A row still being made.
  public static let pendingOpacity: Double = 0.5

  // MARK: Tabs

  public static let tab = Font.system(.footnote)
  public static let tabCount = Font.system(.caption, weight: .medium)
  public static let tabInk = NessaColor.quietInk
  public static let tabCountInk = NessaColor.quietInk.opacity(0.7)
  public static let tabGap: CGFloat = 18
  public static let tabCountGap: CGFloat = NessaSpacing.xxs
  public static let tabVertical: CGFloat = NessaSpacing.xs
  public static let tabUnderline: CGFloat = 1.5
  public static let tabRule = NessaColor.hairline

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
  public static let labelDot: CGFloat = 6
  /// The pill that picks a project in the new task sheet.
  public static let pickerHeight: CGFloat = 28

  // MARK: A task's page

  public static let title = Font.system(.title2, weight: .semibold)
  public static let titleTracking: CGFloat = -0.5
  public static let crumbInk = NessaColor.quietInk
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
  public static let divider = NessaColor.hairline

  // MARK: Activity

  public static let event = Font.system(.caption)
  public static let eventInk = NessaColor.quietInk
  public static let eventNameInk = NessaColor.ink.opacity(0.85)
  public static let timeInk = NessaColor.quietInk.opacity(0.7)
  public static let eventVertical: CGFloat = 7
  public static let eventGlyphSlot: CGFloat = 18
  public static let commentName = Font.system(.footnote, weight: .semibold)
  public static let commentTime = Font.system(.caption)
  public static let agentTag = Font.system(.caption2)
  public static let agentTagInk = Color(hex: 0x8F97E8)
  public static let commentBody = Font.system(.subheadline)
  public static let commentInk = NessaColor.ink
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
