import SwiftUI

/// Column widths and rail geometry for ``NessaWorkspaceShell``.
public enum NessaWorkspaceLayout {
  /// Landscape sidebar column width (`220 pt`).
  public static let sidebarWidth: CGFloat = 220
  /// Landscape list column width when the sidebar is visible (`304 pt`).
  public static let listWidth: CGFloat = 304
  /// Landscape list column width when the sidebar is hidden (`340 pt`).
  public static let wideListWidth: CGFloat = 340
  /// Upright Duo list column width (`300 pt`).
  public static let uprightListWidth: CGFloat = 300
  /// Upright Duo slide-over sidebar drawer width (`300 pt`).
  public static let uprightDrawerWidth: CGFloat = 300
  /// Right-edge side icons rail width (`44 pt`).
  public static let sideIconsWidth: CGFloat = 44
  /// Vertical hairline width between columns.
  public static let dividerWidth: CGFloat = 1

  /// Resolves the list column width for the given shell configuration.
  public static func resolvedListWidth(upright: Bool, sidebarShown: Bool) -> CGFloat {
    if upright { return uprightListWidth }
    return sidebarShown ? listWidth : wideListWidth
  }
}

/// Multi-column shell for open Duo and wide workspace windows.
///
/// Arranges `sidebar`, `list`, `detail`, and optional `sideIcons` slots without knowing
/// about features or view models. Respects `WorkScreenStyle.clockHeight` (196 pt) on the
/// right edge and gates shell transitions on `accessibilityReduceMotion`.
public struct NessaWorkspaceShell<Sidebar: View, List: View, Detail: View, SideIcons: View>: View {
  @Environment(\.nessaScreenInsets) private var screenInsets
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private let width: CGFloat
  private let upright: Bool
  private let sidebarShown: Bool
  @Binding private var sidebarDrawerOpen: Bool
  private let listShown: Bool
  private let detailExpanded: Bool
  private let sidebar: Sidebar
  private let list: List
  private let detail: Detail
  private let sideIcons: SideIcons

  public init(
    width: CGFloat,
    upright: Bool,
    sidebarShown: Bool,
    sidebarDrawerOpen: Binding<Bool>,
    listShown: Bool,
    detailExpanded: Bool,
    @ViewBuilder sidebar: () -> Sidebar,
    @ViewBuilder list: () -> List,
    @ViewBuilder detail: () -> Detail,
    @ViewBuilder sideIcons: () -> SideIcons
  ) {
    self.width = width
    self.upright = upright
    self.sidebarShown = sidebarShown
    _sidebarDrawerOpen = sidebarDrawerOpen
    self.listShown = listShown
    self.detailExpanded = detailExpanded
    self.sidebar = sidebar()
    self.list = list()
    self.detail = detail()
    self.sideIcons = sideIcons()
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
    .animation(reduceMotion ? nil : NessaMotion.standard(), value: detailExpanded)
  }

  private func columns(includeInlineSidebar: Bool) -> some View {
    HStack(spacing: 0) {
      if includeInlineSidebar {
        sidebar
          .padding(.top, screenInsets.top)
          .padding(.bottom, screenInsets.bottom)
          .frame(width: NessaWorkspaceLayout.sidebarWidth)
          .padding(.leading, screenInsets.leading)
        columnDivider
      }

      if listShown && !detailExpanded {
        list
          .frame(
            width: NessaWorkspaceLayout.resolvedListWidth(
              upright: upright,
              sidebarShown: sidebarShown
            )
          )
          .environment(\.nessaScreenPlacement, .list)
        columnDivider
      }

      detail
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.nessaScreenPlacement, .detail)

      if SideIcons.self != EmptyView.self {
        columnDivider
        sideIcons
          .padding(.top, sideIconsTopPadding)
          .padding(.bottom, max(screenInsets.bottom, NessaSpacing.sm))
          .frame(width: max(NessaWorkspaceLayout.sideIconsWidth, screenInsets.trailing))
          .frame(maxHeight: .infinity, alignment: .top)
      }
    }
    .frame(minWidth: min(width, 1), maxWidth: .infinity, maxHeight: .infinity)
  }

  private var sideIconsTopPadding: CGFloat {
    if upright {
      return max(WorkScreenStyle.titleTop + WorkScreenStyle.titleHeight, screenInsets.top)
    }
    return WorkScreenStyle.clockHeight
  }

  private var columnDivider: some View {
    Rectangle()
      .fill(NessaColor.hairline)
      .frame(width: NessaWorkspaceLayout.dividerWidth)
      .ignoresSafeArea()
      .accessibilityHidden(true)
  }
}

extension NessaWorkspaceShell where SideIcons == EmptyView {
  public init(
    width: CGFloat,
    upright: Bool,
    sidebarShown: Bool,
    sidebarDrawerOpen: Binding<Bool>,
    listShown: Bool,
    detailExpanded: Bool,
    @ViewBuilder sidebar: () -> Sidebar,
    @ViewBuilder list: () -> List,
    @ViewBuilder detail: () -> Detail
  ) {
    self.init(
      width: width,
      upright: upright,
      sidebarShown: sidebarShown,
      sidebarDrawerOpen: sidebarDrawerOpen,
      listShown: listShown,
      detailExpanded: detailExpanded,
      sidebar: sidebar,
      list: list,
      detail: detail
    ) { EmptyView() }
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
    WorkspaceShellPreviewSlot(label: "Sidebar\n220", color: NessaColor.accent)
  } list: {
    WorkspaceShellPreviewSlot(label: "List\n304", color: NessaColor.added)
  } detail: {
    WorkspaceShellPreviewSlot(label: "Detail", color: NessaColor.warning)
  } sideIcons: {
    WorkspaceShellPreviewSlot(label: "Icons", color: NessaColor.removed)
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
  } sideIcons: {
    WorkspaceShellPreviewSlot(label: "Icons", color: NessaColor.removed)
  }
  .frame(width: 1024, height: 680)
  .preferredColorScheme(.light)
}
