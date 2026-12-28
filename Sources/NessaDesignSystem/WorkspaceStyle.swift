import SwiftUI

/// The measures of an opened iPhone Duo: a sidebar, a list and the thing opened from it.
public enum WorkspaceStyle {
  /// The least width and height that hold more than one column.
  public static let minimum: CGFloat = 600
  /// The least width at which the sidebar stands beside the list instead of sliding over it.
  public static let besideMinimum: CGFloat = 860
  public static let sidebar: CGFloat = 240
  public static let list: CGFloat = 267
  /// The list with the sidebar put away: a little wider, the rest goes to the thing beside it.
  public static let wideList: CGFloat = 340
  /// The list on a Duo held upright, where the thing beside it needs the room more.
  public static let uprightList: CGFloat = 300
  /// How wide the sidebar opens over the columns when it can't stand beside them.
  public static let drawer: CGFloat = 300
  public static func list(in width: CGFloat, besideSidebar: Bool) -> CGFloat {
    if besideSidebar { return list }
    return width < besideMinimum ? uprightList : wideList
  }
  /// Whether a window this size shows columns.
  public static func fits(_ size: CGSize) -> Bool {
    size.width >= minimum && size.height >= minimum
  }
}

/// The columns side by side, each edge to edge with a hairline between.
public struct NessaWorkspace<Sidebar: View, List: View, Detail: View>: View {
  let width: CGFloat
  let sidebarShown: Bool
  let listShown: Bool
  let sidebar: Sidebar
  let list: List
  let detail: Detail
  @Environment(\.nessaScreenInsets) private var insets
  public init(
    width: CGFloat, sidebarShown: Bool, listShown: Bool, @ViewBuilder sidebar: () -> Sidebar,
    @ViewBuilder list: () -> List, @ViewBuilder detail: () -> Detail
  ) {
    self.width = width
    self.sidebarShown = sidebarShown
    self.listShown = listShown
    self.sidebar = sidebar()
    self.list = list()
    self.detail = detail()
  }

  public var body: some View {
    HStack(spacing: 0) {
      if sidebarShown {
        // The sidebar keeps clear of the screen's edges itself; each column's own bar does.
        sidebar
          .padding(.top, insets.top).padding(.bottom, insets.bottom)
          .frame(width: WorkspaceStyle.sidebar)
          .padding(.leading, insets.leading)
        line
      }
      if listShown {
        list.frame(width: WorkspaceStyle.list(in: width, besideSidebar: sidebarShown))
        line
      }
      detail.frame(maxWidth: .infinity)
    }
    .background(NessaColor.background.ignoresSafeArea())
  }

  private var line: some View {
    Rectangle().fill(NessaColor.hairline).frame(width: MessagesStyle.rowDivider)
      .ignoresSafeArea()
      .accessibilityHidden(true)
  }
}
