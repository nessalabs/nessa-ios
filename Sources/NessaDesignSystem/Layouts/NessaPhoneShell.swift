import SwiftUI

/// Single-column shell for narrow phone windows.
///
/// Hosts the active screen content and optionally displays a bottom bar on top-level
/// tab roots. Uses keyboard-stripped `nessaScreenInsets` so the bottom bar clears the
/// home indicator without jumping when the keyboard opens.
public struct NessaPhoneShell<Content: View, BottomBar: View>: View {
  @Environment(\.nessaScreenInsets) private var screenInsets
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private let showsBottomBar: Bool
  private let content: Content
  private let bottomBar: BottomBar

  public init(
    showsBottomBar: Bool = true,
    @ViewBuilder content: () -> Content,
    @ViewBuilder bottomBar: () -> BottomBar
  ) {
    self.showsBottomBar = showsBottomBar
    self.content = content()
    self.bottomBar = bottomBar()
  }

  public var body: some View {
    let below = max(screenInsets.bottom, NessaSpacing.xs)
    let bar = NessaMetrics.phone.bottomBarHeight
    ZStack(alignment: .bottom) {
      content
        .frame(maxWidth: .infinity, maxHeight: .infinity)

      if showsBottomBar {
        bottomBar
          .padding(.horizontal, NessaMetrics.phone.pageMargin)
          .padding(.bottom, below)
          // What scrolls under the bar is gone before the screen's edge.
          .background(alignment: .bottom) {
            LinearGradient(
              stops: [
                .init(color: NessaColor.ground.opacity(0), location: 0),
                .init(color: NessaColor.ground, location: bar / (bar + below)),
              ], startPoint: .top, endPoint: .bottom
            )
            .allowsHitTesting(false)
          }
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
    .background(NessaColor.ground.ignoresSafeArea())
    .environment(\.nessaScreenPlacement, .alone)
    .environment(\.nessaMetrics, .phone)
    .animation(reduceMotion ? nil : NessaMotion.standard(), value: showsBottomBar)
  }
}

// MARK: - Previews

#Preview("PhoneShell — Dark") {
  NessaPhoneShell(showsBottomBar: true) {
    NessaScreenFrame("Today", isTabTitle: true) {
      RoundedRectangle(cornerRadius: NessaRadius.card, style: .continuous)
        .fill(NessaColor.surface)
        .padding(NessaSpacing.md)
    }
  } bottomBar: {
    RoundedRectangle(cornerRadius: NessaRadius.pill, style: .continuous)
      .fill(NessaColor.surface)
      .frame(height: NessaMetrics.phone.bottomBarHeight)
      .overlay(Text("BottomBar").nessaFont(.age).foregroundStyle(NessaColor.quietInk))
  }
  .preferredColorScheme(.dark)
}

#Preview("PhoneShell — Light (Hidden Bar)") {
  NessaPhoneShell(showsBottomBar: false) {
    NessaScreenFrame("Chat", back: {}) {
      RoundedRectangle(cornerRadius: NessaRadius.card, style: .continuous)
        .fill(NessaColor.surface)
        .padding(NessaSpacing.md)
    }
  } bottomBar: {
    EmptyView()
  }
  .preferredColorScheme(.light)
}
