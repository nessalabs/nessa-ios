import SwiftUI

/// Column widths and rail geometry for ``NessaWorkspaceShell``.
public enum NessaWorkspaceLayout {
  /// How much of the window the list takes. Beside the sidebar the two always take one half and
  /// what opens the other, so nothing but a guide moves the line off an opened Duo's fold.
  public enum ListRoom: Equatable, Sendable {
    /// Half the window, up to an opened Duo's fold: nothing is open beside it.
    case window
    /// As much as the thing beside it: both are read together.
    case shared
    /// A narrow list of what opens beside it.
    case narrow
  }

  /// Landscape sidebar column width (`208 pt`).
  public static let sidebarWidth: CGFloat = 208
  /// The least a list beside the sidebar takes, in windows whose half has no room for both.
  public static let leastListWidth: CGFloat = 240
  /// Landscape list column width when the sidebar is hidden (`340 pt`).
  public static let wideListWidth: CGFloat = 340
  /// Upright Duo list column width (`300 pt`).
  public static let uprightListWidth: CGFloat = 300
  /// Upright Duo slide-over sidebar drawer width (`300 pt`).
  public static let uprightDrawerWidth: CGFloat = 300
  /// Vertical hairline width between columns.
  public static let dividerWidth: CGFloat = 1

  /// Resolves the list column width for the given shell configuration.
  public static func resolvedListWidth(
    window: CGFloat, upright: Bool, sidebarShown: Bool, room: ListRoom
  ) -> CGFloat {
    let half = (window / 2).rounded()
    if sidebarShown && !upright {
      let rest = max(leastListWidth, half - sidebarWidth - dividerWidth)
      return room == .shared ? max(rest, ((window - sidebarWidth) / 2).rounded()) : rest
    }
    let narrow = upright ? uprightListWidth : wideListWidth
    return room == .narrow ? narrow : max(narrow, half)
  }
}

/// Multi-column shell for open Duo and wide workspace windows.
///
/// Arranges the `sidebar`, `list` and `detail` slots without knowing about features or view
/// models. The columns draw their own title lines and right edge (``NessaListColumn``,
/// ``NessaDetailColumn``).
public struct NessaWorkspaceShell<Sidebar: View, List: View, Detail: View>: View {
  @Environment(\.nessaScreenInsets) private var screenInsets
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private let width: CGFloat
  private let upright: Bool
  private let sidebarShown: Bool
  @Binding private var sidebarDrawerOpen: Bool
  private let listShown: Bool
  private let listRoom: NessaWorkspaceLayout.ListRoom
  private let detailExpanded: Bool
  private let sidebar: Sidebar
  private let list: List
  private let detail: Detail

  public init(
    width: CGFloat,
    upright: Bool,
    sidebarShown: Bool,
    sidebarDrawerOpen: Binding<Bool>,
    listShown: Bool,
    listRoom: NessaWorkspaceLayout.ListRoom = .narrow,
    detailExpanded: Bool,
    @ViewBuilder sidebar: () -> Sidebar,
    @ViewBuilder list: () -> List,
    @ViewBuilder detail: () -> Detail
  ) {
    self.width = width
    self.upright = upright
    self.sidebarShown = sidebarShown
    _sidebarDrawerOpen = sidebarDrawerOpen
    self.listShown = listShown
    self.listRoom = listRoom
    self.detailExpanded = detailExpanded
    self.sidebar = sidebar()
    self.list = list()
    self.detail = detail()
  }

  public var body: some View {
    Group {
      if upright {
        NessaSideDrawer(
          isOpen: $sidebarDrawerOpen,
          edgeDragEnabled: !detailExpanded,
          openWidth: NessaWorkspaceLayout.uprightDrawerWidth
        ) {
          sidebar
            .background(NessaColor.ground)
        } content: {
          columns(includeInlineSidebar: false)
        }
      } else {
        columns(includeInlineSidebar: sidebarShown && !detailExpanded)
      }
    }
    .background(NessaColor.ground.ignoresSafeArea())
    .environment(\.nessaMetrics, .duo)
    .animation(reduceMotion ? nil : NessaMotion.standard(), value: sidebarShown)
    .animation(reduceMotion ? nil : NessaMotion.standard(), value: listShown)
    .animation(reduceMotion ? nil : NessaMotion.standard(), value: listRoom)
    .animation(reduceMotion ? nil : NessaMotion.standard(), value: detailExpanded)
  }

  private func columns(includeInlineSidebar: Bool) -> some View {
    HStack(spacing: 0) {
      if includeInlineSidebar {
        sidebar
          .frame(width: NessaWorkspaceLayout.sidebarWidth)
          .padding(.leading, screenInsets.leading)
        columnDivider
      }

      if listShown && !detailExpanded {
        list
          .frame(
            width: NessaWorkspaceLayout.resolvedListWidth(
              window: width,
              upright: upright,
              sidebarShown: sidebarShown,
              room: listRoom
            )
          )
          .environment(\.nessaScreenPlacement, .list)
        columnDivider
      }

      detail
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.nessaScreenPlacement, .detail)
    }
    .frame(minWidth: min(width, 1), maxWidth: .infinity, maxHeight: .infinity)
  }

  private var columnDivider: some View {
    Rectangle()
      .fill(NessaColor.hairline)
      .frame(width: NessaWorkspaceLayout.dividerWidth)
      .ignoresSafeArea()
      .accessibilityHidden(true)
  }
}

// MARK: - Previews

private struct WorkspaceShellPreviewSlot: View {
  let label: String
  let color: Color

  var body: some View {
    ZStack {
      color.opacity(0.22)
      Text(label)
        .nessaFont(.age)
        .foregroundStyle(NessaColor.ink)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

#Preview("WorkspaceShell — Landscape (Dark)") {
  NessaWorkspaceShell(
    width: 1024,
    upright: false,
    sidebarShown: true,
    sidebarDrawerOpen: .constant(false),
    listShown: true,
    detailExpanded: false
  ) {
    WorkspaceShellPreviewSlot(label: "Sidebar", color: NessaColor.accent)
  } list: {
    WorkspaceShellPreviewSlot(label: "List", color: NessaColor.added)
  } detail: {
    WorkspaceShellPreviewSlot(label: "Detail", color: NessaColor.warning)
  }
  .frame(width: 1024, height: 680)
  .preferredColorScheme(.dark)
}

#Preview("WorkspaceShell — Expanded (Light)") {
  NessaWorkspaceShell(
    width: 1024,
    upright: false,
    sidebarShown: true,
    sidebarDrawerOpen: .constant(false),
    listShown: true,
    detailExpanded: true
  ) {
    WorkspaceShellPreviewSlot(label: "Sidebar", color: NessaColor.accent)
  } list: {
    WorkspaceShellPreviewSlot(label: "List", color: NessaColor.added)
  } detail: {
    WorkspaceShellPreviewSlot(label: "Expanded Detail", color: NessaColor.warning)
  }
  .frame(width: 1024, height: 680)
  .preferredColorScheme(.light)
}
