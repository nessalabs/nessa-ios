import SwiftUI

/// A row's name with what stands after it: beside the name, or under it at the largest text,
/// where one line for both would leave the name a letter or two. The name takes the free width.
public struct NessaNameAndEnd<Content: View>: View {
  private let gap: CGFloat
  private let content: Content
  @Environment(\.dynamicTypeSize) private var textSize
  public init(gap: CGFloat = NessaSpacing.xs, @ViewBuilder content: () -> Content) {
    self.gap = gap
    self.content = content()
  }
  public var body: some View {
    let layout =
      textSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
      : AnyLayout(HStackLayout(spacing: gap))
    layout { content }
  }
}
