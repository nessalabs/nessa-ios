import SwiftUI

/// Corner radius tokens for Nessa surfaces and controls.
public enum NessaRadius {
  /// Small controls and input fields.
  public static let control: CGFloat = 12
  /// List rows (`14 pt` on both phone and Duo).
  public static let row: CGFloat = 14
  /// Question answer options on phone (`15 pt`; Duo uses `metrics.answerRadius`).
  public static let answer: CGFloat = 15
  /// Standard cards (`16 pt` on both phone and Duo).
  public static let card: CGFloat = 16
  /// Question cards on phone (`22 pt`; Duo uses `metrics.questionCardRadius`).
  public static let questionCard: CGFloat = 22
  /// Sheets on phone (`29 pt`; Duo uses `metrics.sheetRadius`).
  public static let sheet: CGFloat = 29
  /// Full capsule / pill corners.
  public static let pill: CGFloat = 999

  // MARK: - Compatibility Alias

  /// Existing extra-large radius (`22 pt`).
  public static let xl: CGFloat = 22
}
