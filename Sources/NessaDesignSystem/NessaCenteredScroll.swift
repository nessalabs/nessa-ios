import SwiftUI

/// A scrolling page whose content stands in the middle while it fits. Content taller than
/// the page starts at its top, also when it grows while it is shown.
public struct NessaCenteredScroll<Content: View>: View {
  @State private var height: CGFloat = 0
  private let content: Content

  public init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  public var body: some View {
    ScrollView {
      content.frame(maxWidth: .infinity, minHeight: height)
    }
    .onScrollGeometryChange(for: CGFloat.self) {
      $0.containerSize.height
    } action: { _, now in
      height = now
    }
  }
}
