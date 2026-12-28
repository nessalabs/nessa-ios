import SwiftUI

/// A project's Artifacts list: a small rounded tile with the kind's glyph, a title, a quiet
/// line saying what it is and where it came from, and its age.
public enum ArtifactsStyle {
  public static let tile: CGFloat = 30
  public static let tileRadius: CGFloat = 8
  public static let tileGlyph = Font.system(size: 14, weight: .regular)
  /// The slot the tile sits in, so every row's text starts on one line.
  public static let tileSlot: CGFloat = 40
  public static let rowHeight: CGFloat = 58
  public static let title = Font.system(.subheadline, weight: .medium)
  public static let detail = Font.system(.footnote)
  public static let sectionGap: CGFloat = NessaSpacing.md
}
