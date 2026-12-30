import SwiftUI

/// Environment-driven layout and sizing metrics for Phone vs. open Duo form factors.
///
/// Shells inject `.phone` or `.duo` once at the root via `\.nessaMetrics`.
/// Components read `@Environment(\.nessaMetrics)` instead of querying device types.
public struct NessaMetrics: Sendable, Equatable {
  // MARK: - Typography (Default Dynamic Type Sizes)

  public let textSize: CGFloat
  public let secondLineSize: CGFloat
  public let ageSize: CGFloat
  public let tabTitleSize: CGFloat
  public let tabTitleLineHeight: CGFloat
  public let pageTitleSize: CGFloat
  public let pageTitleLineHeight: CGFloat
  public let questionSize: CGFloat
  public let questionLineHeight: CGFloat

  // MARK: - Layout & Grouping

  /// Horizontal margin for standalone screens and list columns (20 pt phone, 14 pt Duo list).
  public let pageMargin: CGFloat
  /// Horizontal margin for detail columns (20 pt phone, 22 pt Duo detail).
  public let detailMargin: CGFloat
  /// Vertical space between groups (23 pt phone, 21 pt Duo).
  public let groupGap: CGFloat

  // MARK: - Rows, Cards & Answers

  public let rowMinHeight: CGFloat
  public let rowRadius: CGFloat
  public let cardRadius: CGFloat
  public let questionCardRadius: CGFloat
  public let answerMinHeight: CGFloat
  public let answerRadius: CGFloat

  // MARK: - Avatars & Controls

  public let avatarSize: CGFloat
  public let stackedAvatarSize: CGFloat
  public let roundButtonSize: CGFloat
  public let mainButtonHeight: CGFloat
  public let messageBoxMinHeight: CGFloat
  public let segmentHeight: CGFloat

  // MARK: - Tabs, Bars & Sheets

  public let projectTabHeight: CGFloat
  public let projectTabStripHeight: CGFloat
  /// Width of the Duo's right-edge side icon column (`0` on phone, `44` on Duo).
  public let sideIconSize: CGFloat
  /// Height of the bottom tab bar (`56` on phone, `0` on Duo).
  public let bottomBarHeight: CGFloat
  /// Diameter of the round New button beside the bottom bar (`56` on phone, `0` on Duo).
  public let newButtonSize: CGFloat
  public let sheetRadius: CGFloat
  /// Minimum interactive press target in points (`44`).
  public let minTapTarget: CGFloat

  public init(
    textSize: CGFloat,
    secondLineSize: CGFloat,
    ageSize: CGFloat,
    tabTitleSize: CGFloat,
    tabTitleLineHeight: CGFloat,
    pageTitleSize: CGFloat,
    pageTitleLineHeight: CGFloat,
    questionSize: CGFloat,
    questionLineHeight: CGFloat,
    pageMargin: CGFloat,
    detailMargin: CGFloat,
    groupGap: CGFloat,
    rowMinHeight: CGFloat,
    rowRadius: CGFloat,
    cardRadius: CGFloat,
    questionCardRadius: CGFloat,
    answerMinHeight: CGFloat,
    answerRadius: CGFloat,
    avatarSize: CGFloat,
    stackedAvatarSize: CGFloat,
    roundButtonSize: CGFloat,
    mainButtonHeight: CGFloat,
    messageBoxMinHeight: CGFloat,
    segmentHeight: CGFloat,
    projectTabHeight: CGFloat,
    projectTabStripHeight: CGFloat,
    sideIconSize: CGFloat,
    bottomBarHeight: CGFloat,
    newButtonSize: CGFloat,
    sheetRadius: CGFloat,
    minTapTarget: CGFloat = NessaSpacing.minTapTarget
  ) {
    self.textSize = textSize
    self.secondLineSize = secondLineSize
    self.ageSize = ageSize
    self.tabTitleSize = tabTitleSize
    self.tabTitleLineHeight = tabTitleLineHeight
    self.pageTitleSize = pageTitleSize
    self.pageTitleLineHeight = pageTitleLineHeight
    self.questionSize = questionSize
    self.questionLineHeight = questionLineHeight
    self.pageMargin = pageMargin
    self.detailMargin = detailMargin
    self.groupGap = groupGap
    self.rowMinHeight = rowMinHeight
    self.rowRadius = rowRadius
    self.cardRadius = cardRadius
    self.questionCardRadius = questionCardRadius
    self.answerMinHeight = answerMinHeight
    self.answerRadius = answerRadius
    self.avatarSize = avatarSize
    self.stackedAvatarSize = stackedAvatarSize
    self.roundButtonSize = roundButtonSize
    self.mainButtonHeight = mainButtonHeight
    self.messageBoxMinHeight = messageBoxMinHeight
    self.segmentHeight = segmentHeight
    self.projectTabHeight = projectTabHeight
    self.projectTabStripHeight = projectTabStripHeight
    self.sideIconSize = sideIconSize
    self.bottomBarHeight = bottomBarHeight
    self.newButtonSize = newButtonSize
    self.sheetRadius = sheetRadius
    self.minTapTarget = minTapTarget
  }

  /// Metrics for narrow phone windows and closed Duo.
  public static let phone = NessaMetrics(
    textSize: 16,
    secondLineSize: 14,
    ageSize: 13,
    tabTitleSize: 28,
    tabTitleLineHeight: 36,
    pageTitleSize: 24,
    pageTitleLineHeight: 30,
    questionSize: 18,
    questionLineHeight: 24,
    pageMargin: 20,
    detailMargin: 20,
    groupGap: 23,
    rowMinHeight: 58,
    rowRadius: 14,
    cardRadius: 16,
    questionCardRadius: 22,
    answerMinHeight: 52,
    answerRadius: 15,
    avatarSize: 40,
    stackedAvatarSize: 28,
    roundButtonSize: 40,
    mainButtonHeight: 45,
    messageBoxMinHeight: 45,
    segmentHeight: 31,
    projectTabHeight: 36,
    projectTabStripHeight: 42,
    sideIconSize: 0,
    bottomBarHeight: 56,
    newButtonSize: 56,
    sheetRadius: 29
  )

  /// Metrics for open Duo workspace windows.
  public static let duo = NessaMetrics(
    textSize: 15,
    secondLineSize: 13.5,
    ageSize: 12.5,
    tabTitleSize: 23,
    tabTitleLineHeight: 38,
    pageTitleSize: 22,
    pageTitleLineHeight: 28,
    questionSize: 17,
    questionLineHeight: 23,
    pageMargin: 14,
    detailMargin: 22,
    groupGap: 21,
    rowMinHeight: 53,
    rowRadius: 14,
    cardRadius: 16,
    questionCardRadius: 16,
    answerMinHeight: 48,
    answerRadius: 13,
    avatarSize: 36,
    stackedAvatarSize: 28,
    roundButtonSize: 38,
    mainButtonHeight: 39,
    messageBoxMinHeight: 42,
    segmentHeight: 31,
    projectTabHeight: 44,
    projectTabStripHeight: 44,
    sideIconSize: 44,
    bottomBarHeight: 0,
    newButtonSize: 0,
    sheetRadius: 24
  )
}

private struct NessaMetricsKey: EnvironmentKey {
  static let defaultValue: NessaMetrics = .phone
}

extension EnvironmentValues {
  /// The active sizing metrics (`.phone` or `.duo`) provided by the enclosing layout shell.
  public var nessaMetrics: NessaMetrics {
    get { self[NessaMetricsKey.self] }
    set { self[NessaMetricsKey.self] = newValue }
  }
}
