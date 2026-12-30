import SwiftUI

/// Shell for the closed Duo form factor (~466 × 678 pt with a trailing clock column).
///
/// Renders full-height phone content on the leading side and places the vertical
/// navigation rail (`sideBar`) in the trailing column below `WorkScreenStyle.clockHeight`
/// (196 pt).
public struct NessaClosedDuoShell<Content: View, SideBar: View>: View {
  @Environment(\.nessaScreenInsets) private var screenInsets
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private let showsSideBar: Bool
  private let content: Content
  private let sideBar: SideBar

  public init(
    showsSideBar: Bool = true,
    @ViewBuilder content: () -> Content,
    @ViewBuilder sideBar: () -> SideBar
  ) {
    self.showsSideBar = showsSideBar
    self.content = content()
    self.sideBar = sideBar()
  }

  public var body: some View {
    HStack(spacing: 0) {
      content
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)

      if showsSideBar {
        Rectangle()
          .fill(NessaColor.hairline)
          .frame(width: 1)
          .ignoresSafeArea()
          .accessibilityHidden(true)

        sideBar
          .padding(.top, WorkScreenStyle.clockHeight)
          .padding(.bottom, max(screenInsets.bottom, NessaSpacing.sm))
          .frame(width: max(NessaSpacing.minTapTarget, screenInsets.trailing))
          .frame(maxHeight: .infinity, alignment: .top)
          .transition(.move(edge: .trailing).combined(with: .opacity))
      }
    }
    .background(NessaColor.ground.ignoresSafeArea())
    .environment(\.nessaScreenPlacement, .alone)
    .environment(\.nessaMetrics, .phone)
    .animation(reduceMotion ? nil : NessaMotion.standard(), value: showsSideBar)
  }
}

// MARK: - Previews

#Preview("ClosedDuoShell — Dark") {
  NessaClosedDuoShell(showsSideBar: true) {
    NessaScreenFrame("Today", isTabTitle: true) {
      RoundedRectangle(cornerRadius: NessaRadius.card, style: .continuous)
        .fill(NessaColor.surface)
        .padding(NessaSpacing.md)
    }
  } sideBar: {
    VStack(spacing: NessaSpacing.sm) {
      ForEach(0..<4, id: \.self) { _ in
        Circle().fill(NessaColor.control).frame(width: 36, height: 36)
      }
      Spacer(minLength: 0)
      Circle().fill(NessaColor.ink).frame(width: 40, height: 40)
    }
  }
  .environment(\.nessaScreenInsets, EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84))
  .frame(width: 466, height: 678)
  .preferredColorScheme(.dark)
}

#Preview("ClosedDuoShell — Light") {
  NessaClosedDuoShell(showsSideBar: true) {
    NessaScreenFrame("Projects", isTabTitle: true) {
      RoundedRectangle(cornerRadius: NessaRadius.card, style: .continuous)
        .fill(NessaColor.surface)
        .padding(NessaSpacing.md)
    }
  } sideBar: {
    VStack(spacing: NessaSpacing.sm) {
      ForEach(0..<4, id: \.self) { _ in
        Circle().fill(NessaColor.control).frame(width: 36, height: 36)
      }
      Spacer(minLength: 0)
    }
  }
  .environment(\.nessaScreenInsets, EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84))
  .frame(width: 466, height: 678)
  .preferredColorScheme(.light)
}
