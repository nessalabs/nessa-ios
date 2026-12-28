import SwiftUI

/// The square at a work row's start, as tall as the row's two lines of text.
public struct WorkMark<Content: View>: View {
  private let fill: Color
  private let content: Content
  @ScaledMetric(relativeTo: .subheadline) private var side = WorkMarkStyle.side
  public init(fill: Color = WorkStyle.fieldFill, @ViewBuilder content: () -> Content) {
    self.fill = fill
    self.content = content()
  }
  public var body: some View {
    let side = min(side, WorkMarkStyle.largestSide)
    content
      .frame(width: side, height: side)
      .background(fill)
      .clipShape(
        RoundedRectangle(cornerRadius: side * WorkMarkStyle.roundness, style: .continuous)
      )
      .accessibilityHidden(true)
  }
}

public enum WorkMarkStyle {
  public static let side: CGFloat = 36
  public static let largestSide: CGFloat = 56
  /// The corner's radius as a part of the side.
  public static let roundness: CGFloat = 0.28
}
