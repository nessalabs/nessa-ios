import SwiftUI

/// When a window holds columns. How wide each is: ``NessaWorkspaceLayout``.
public enum WorkspaceStyle {
  /// The least width and height that hold more than one column.
  public static let minimum: CGFloat = 600
  /// The least width at which the sidebar stands beside the list instead of sliding over it.
  public static let besideMinimum: CGFloat = 860
  /// Whether a window this size shows columns.
  public static func fits(_ size: CGSize) -> Bool {
    size.width >= minimum && size.height >= minimum
  }
}
