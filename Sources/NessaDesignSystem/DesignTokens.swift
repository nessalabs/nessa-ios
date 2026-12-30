import SwiftUI

// Core tokens now live under `Sources/NessaDesignSystem/Tokens/`:
// - Colors.swift (`NessaColor`, `Color(hex:)`)
// - Type.swift (`NessaType`, `NessaTypeRole`, `View.nessaFont(_:)`)
// - Spacing.swift (`NessaSpacing`)
// - Radii.swift (`NessaRadius`)
// - Motion.swift (`NessaMotion`)
// - Metrics.swift (`NessaMetrics`, `EnvironmentValues.nessaMetrics`)

/// Typography and spacing for long-form editorial documents (decision docs, specs, issues).
public enum NessaDocumentStyle {
  public static let title = Font.system(.title2, weight: .semibold)
  public static let heading = Font.system(.callout, weight: .semibold)
  public static let body = Font.system(.subheadline)
  public static let bodyInk = NessaColor.foreground.opacity(0.86)
  public static let lineSpacing: CGFloat = 5
  public static let blockSpacing: CGFloat = 12
  public static let headingTopSpacing: CGFloat = 10
  public static let floatingButtonHeight: CGFloat = 44
  /// The floating Decide button's lift off the document.
  public static let floatingShadow = Color.black.opacity(0.45)
  public static let floatingShadowRadius: CGFloat = 12
  public static let floatingShadowY: CGFloat = 4
  /// Bottom clearance so the last paragraph scrolls clear of the floating button.
  public static let floatingClearance: CGFloat = 96
  /// The tinted wash behind a decision's category label.
  public static let categoryWash = NessaColor.accent.opacity(0.14)
  /// The outline around the selected choice in the decision sheet.
  public static let selectedStroke: CGFloat = 1.5
  /// A finished checklist item's box.
  public static let taskDoneInk = Color(hex: 0x5E6AD2)
}
