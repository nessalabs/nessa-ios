import NessaDesignSystem
import SwiftUI

/// Concrete layout shell chosen strictly from window size and system safe-area insets.
/// Never branches on device names.
enum AppShellKind: Equatable, Sendable {
  case phone
  /// The system keeps the window's outer edge for the tabs and a page's own buttons.
  case sideBar(HorizontalEdge)
  case workspace(upright: Bool)

  /// The least inset at a side that is a column for controls (~84 pt): on a closed Duo at the
  /// trailing side, and in split view on an opened one at the side away from the other app.
  static let sideBarThreshold: CGFloat = 60

  /// Chooses the appropriate shell for a window of `size` with system `insets`.
  static func choose(size: CGSize, insets: EdgeInsets) -> AppShellKind {
    if WorkspaceStyle.fits(size) {
      return .workspace(upright: size.width < WorkspaceStyle.besideMinimum)
    }
    guard max(insets.leading, insets.trailing) >= sideBarThreshold else { return .phone }
    return .sideBar(insets.leading > insets.trailing ? .leading : .trailing)
  }

  var isWorkspace: Bool {
    if case .workspace = self { return true }
    return false
  }

  var isUprightWorkspace: Bool {
    if case .workspace(let upright) = self { return upright }
    return false
  }

  /// Whether the workspace has enough horizontal width to dock the sidebar beside the list.
  var supportsSidebarBeside: Bool {
    if case .workspace(let upright) = self { return !upright }
    return false
  }

  /// Design-system metrics preset owned by this shell.
  var metrics: NessaMetrics {
    isWorkspace ? .duo : .phone
  }
}

/// Measures the window's full size and keyboard-stripped safe-area insets without stripping
/// container safe areas from descendant shells (such as ``NessaSideDrawer``), selects the
/// matching ``AppShellKind``, and injects `nessaScreenInsets` and `nessaMetrics`.
struct ShellChooser<Content: View>: View {
  @Binding var shell: AppShellKind
  @Binding var windowSize: CGSize
  @ViewBuilder let content: (AppShellKind, CGSize) -> Content

  /// Height between safe areas without the keyboard's inset; nil until first measured.
  @State private var clearHeight: CGFloat?
  @State private var measuredInsets = EdgeInsets()

  private struct WindowMeasurement: Equatable, Sendable {
    let fullSize: CGSize
    let insets: EdgeInsets
  }

  var body: some View {
    let screenInsets = keyboardStrippedInsets(measuredInsets, fullHeight: windowSize.height)
    content(shell, windowSize)
      .environment(\.nessaScreenInsets, screenInsets)
      .environment(\.nessaMetrics, shell.metrics)
      .onGeometryChange(for: WindowMeasurement.self) { proxy in
        let insets = proxy.safeAreaInsets
        let full = CGSize(
          width: proxy.size.width + insets.leading + insets.trailing,
          height: proxy.size.height + insets.top + insets.bottom
        )
        return WindowMeasurement(fullSize: full, insets: insets)
      } action: { measurement in
        measuredInsets = measurement.insets
        windowSize = measurement.fullSize
        let stripped = keyboardStrippedInsets(
          measurement.insets, fullHeight: measurement.fullSize.height
        )
        let nextShell = AppShellKind.choose(size: measurement.fullSize, insets: stripped)
        if shell != nextShell { shell = nextShell }
      }
      .background {
        Color.clear
          .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { clearHeight = $0 }
          .ignoresSafeArea(.keyboard, edges: .bottom)
      }
  }

  /// Strips keyboard height from `insets.bottom` so bottom bars and trailing rails clear the
  /// home indicator without jumping when the keyboard appears.
  private func keyboardStrippedInsets(_ insets: EdgeInsets, fullHeight: CGFloat) -> EdgeInsets {
    guard let clearHeight, fullHeight > 0 else { return insets }
    var stripped = insets
    stripped.bottom = min(insets.bottom, max(fullHeight - insets.top - clearHeight, 0))
    return stripped
  }
}
