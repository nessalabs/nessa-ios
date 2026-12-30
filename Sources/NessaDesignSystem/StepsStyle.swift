import SwiftUI

/// What an agent did, its plan, and what it asks, in a chat: quiet lines between the messages,
/// and one large card for each thing that waits on the person.
public enum StepsStyle {
  /// Between everything in a chat: messages, steps and cards.
  public static let gap: CGFloat = 10
  public static let line = Font.system(.subheadline)
  public static let lineStrong = Font.system(.subheadline, weight: .semibold)
  public static let lineInset: CGFloat = 6
  public static let lineHeight: CGFloat = 44
  public static let lineIcon: CGFloat = 18
  public static let lineChevron: CGFloat = 16
  public static let nowHeight: CGFloat = 32
  /// A row that opens what stands behind it: the changed files, the plan.
  public static let rowHeight: CGFloat = 52
  public static let rowLeading: CGFloat = 16
  public static let rowTrailing: CGFloat = 14

  public static let sheetFill = NessaColor.sheet
  public static let sheetTitle = Font.system(.title3, weight: .semibold)
  public static let sheetInset: CGFloat = NessaSpacing.pageMargin
  public static let closeFill = NessaColor.control
  public static let step = Font.system(.callout)
  public static let stepTime = Font.system(.footnote).monospacedDigit()
  public static let stepGap: CGFloat = NessaSpacing.sm
  public static let stepPadding: CGFloat = 11

  /// Exact text: a command, a call's answer, a changed file.
  public static let exactFill = NessaColor.ground
  public static let exactRadius: CGFloat = NessaRadius.row
  public static let exact = NessaType.mono
  public static let exactLeading: CGFloat = NessaSpacing.xxs
  public static let exactHorizontal: CGFloat = 14
  public static let exactVertical: CGFloat = NessaSpacing.sm
  /// A long one shows this much until the person asks for the rest.
  public static let exactLines = 14
  public static let exactCharacters = 900
  public static let changedLines = 40

  public static let cardFill = NessaColor.surface
  public static let cardRadius: CGFloat = 26
  public static let cardInset: CGFloat = 18
  public static let cardGap: CGFloat = 14
  public static let cardTitle = Font.system(.headline)
  public static let cardRowFill = NessaColor.selected
  public static let commitHeight: CGFloat = 32
  public static let commitHash = Font.system(.caption, design: .monospaced)

  public static let choice = Font.system(.callout, weight: .semibold)
  public static let choiceDetail = Font.system(.footnote)
  public static let choiceFill = NessaColor.option
  public static let chosenFill = NessaColor.optionChosen
  public static let choiceHeight: CGFloat = 64
  public static let choiceRadius: CGFloat = 18
  public static let choicePadding: CGFloat = 10
  public static let fieldRadius: CGFloat = NessaRadius.card
  public static let fieldHeight: CGFloat = 46
  public static let fieldLines = 1...6

  /// The chat's name beside Back, with one action at the bar's other end, or two.
  public static let titleWidth: CGFloat = 236
  public static let titleWidthCrowded: CGFloat = 184
  public static let titleGap: CGFloat = 10
}
