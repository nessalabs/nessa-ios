import SwiftUI

/// A sheet exactly as tall as what it holds, with its buttons at the foot. More than a screen
/// holds scrolls above them.
///
/// Where it stands under a Duo's clock it uses the full width; a taller one keeps clear of it.
public struct NessaFittedSheet<Content: View, Foot: View>: View {
  private let content: Content
  private let foot: Foot
  @State private var contentHeight: CGFloat = 320
  @State private var footHeight: CGFloat = 76
  @State private var underClock = true

  public init(@ViewBuilder content: () -> Content, @ViewBuilder foot: () -> Foot) {
    self.content = content()
    self.foot = foot()
  }

  public var body: some View {
    ScrollView {
      content
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, NessaSpacing.pageMargin)
        .padding(.top, NessaSpacing.xl)
        .padding(.bottom, NessaSpacing.md)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
    }
    .scrollBounceBehavior(.basedOnSize)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      foot
        .padding(.horizontal, NessaSpacing.pageMargin)
        .padding(.vertical, NessaSpacing.sm)
        .frame(maxWidth: .infinity)
        .background(NessaColor.sheet)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footHeight = $0 }
    }
    .onGeometryChange(for: Bool.self) {
      $0.frame(in: .global).minY >= WorkScreenStyle.clockHeight
    } action: {
      underClock = $0
    }
    .ignoresSafeArea(.container, edges: underClock ? .trailing : [])
    .presentationDetents([.height(contentHeight + footHeight)])
    .presentationDragIndicator(.visible)
    .presentationBackground(NessaColor.sheet)
  }
}

#Preview("FittedSheet — Dark") {
  NessaColor.ground
    .sheet(isPresented: .constant(true)) {
      NessaFittedSheet {
        NessaScreenTitle("Push 3 commits to origin?")
      } foot: {
        NessaMainButton("Submit") {}
      }
    }
    .preferredColorScheme(.dark)
}
