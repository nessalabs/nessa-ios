import SwiftUI

/// Buttons in the system's own bar. Where the system keeps a window's outer edge for controls,
/// as on a closed Duo, they stand there under Back; elsewhere at the end of the title's line.
public struct NessaBarItems<Content: View>: ToolbarContent {
  private let content: Content
  private let foot: Bool

  public init(@ViewBuilder content: () -> Content) {
    self.init(foot: false, content: content)
  }

  fileprivate init(foot: Bool, @ViewBuilder content: () -> Content) {
    self.foot = foot
    self.content = content()
  }

  public var body: some ToolbarContent {
    #if os(iOS) && compiler(>=6.4)
      if #available(iOS 27.1, *) {
        group.axisBehavior(.verticalPreferred)
      } else {
        group
      }
    #else
      group
    #endif
  }

  private var group: some ToolbarContent {
    ToolbarItemGroup(placement: placement) {
      content.environment(\.nessaInSystemBar, true)
    }
  }

  private var placement: ToolbarItemPlacement {
    #if os(iOS)
      return foot ? .bottomBar : .automatic
    #else
      return .automatic
    #endif
  }
}

/// A project's places at the foot of that edge, where the tabs stand on a tab's own page.
public struct NessaEdgeTabs<Tab: Hashable>: ToolbarContent {
  private let items: [NessaProjectTabs<Tab>.Item]
  @Binding private var selection: Tab

  public init(items: [NessaProjectTabs<Tab>.Item], selection: Binding<Tab>) {
    self.items = items
    _selection = selection
  }

  public var body: some ToolbarContent {
    NessaBarItems(foot: true) {
      ForEach(items) { item in
        // The bar takes only the picture and the name, and marks what is on by itself.
        Toggle(
          isOn: Binding(
            get: { item.id == selection },
            set: { if $0 { selection = item.id } })
        ) {
          NessaBarLabel(name: item.title, icon: item.icon)
        }
      }
    }
  }
}

extension View {
  /// Keeps the bar's title where it is while the page scrolls; the system would tuck it away,
  /// and leave it so on the next page.
  @ViewBuilder public func nessaBarStays() -> some View {
    #if os(iOS) && compiler(>=6.4)
      if #available(iOS 27.0, *) {
        toolbarMinimizationBehavior(.never, for: .navigationBar)
      } else {
        self
      }
    #else
      self
    #endif
  }
}

/// Tells what it holds which side of the window the system keeps for controls; nil where it
/// keeps none, as on a plain iPhone.
public struct NessaBarEdgeReader<Content: View>: View {
  private let content: (HorizontalEdge?) -> Content

  public init(@ViewBuilder content: @escaping (HorizontalEdge?) -> Content) {
    self.content = content
  }

  public var body: some View {
    #if os(iOS) && compiler(>=6.4)
      if #available(iOS 27.1, *) {
        NessaBarEdgeContent(content: content)
      } else {
        content(nil)
      }
    #else
      content(nil)
    #endif
  }
}

#if os(iOS) && compiler(>=6.4)
  @available(iOS 27.1, *)
  private struct NessaBarEdgeContent<Content: View>: View {
    @Environment(\.toolbarVerticalEdge) private var edge
    let content: (HorizontalEdge?) -> Content

    var body: some View { content(edge) }
  }
#endif
