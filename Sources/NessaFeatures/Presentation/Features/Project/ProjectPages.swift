import NessaDesignSystem
import SwiftUI

/// A project's places one page wide: its coordinator first, then its chats and the rest. They
/// stand in the window's outer edge where the system keeps one for controls, and otherwise in one
/// row over the page. On an opened Duo they are part of its own right edge.
enum ProjectPlaces {
  typealias Item = NessaProjectTabs<ProjectPageTab?>.Item

  /// Nil is the coordinator.
  static func items(_ tabs: [ProjectPageTab]) -> [Item] {
    [Item(id: nil, title: "Coordinator", icon: .chat)]
      + tabs.map { Item(id: $0, title: $0.title, icon: $0.icon) }
  }
}

struct ProjectPlacesRow: View {
  let tabs: [ProjectPageTab]
  @Binding var selection: ProjectPageTab?
  @Environment(\.nessaMetrics) private var metrics

  var body: some View {
    NessaProjectTabs(items: ProjectPlaces.items(tabs), selection: $selection)
      .padding(.horizontal, metrics.pageMargin)
  }
}

/// A project's places around its coordinator's chat; nil on an opened Duo.
struct PlacesAround: ViewModifier {
  let tabs: [ProjectPageTab]?
  let turn: NessaPageTurn
  let onSelect: (ProjectPageTab?) -> Void

  func body(content: Content) -> some View {
    if let tabs {
      let selection = Binding<ProjectPageTab?>(get: { nil }, set: onSelect)
      NessaBarEdgeReader { edge in
        content
          .nessaPageSwipe(ProjectPlaces.items(tabs), selection: selection, turn: turn)
          .messagesBar(edge: .top) {
            if edge == nil { ProjectPlacesRow(tabs: tabs, selection: selection) }
          }
          .toolbar {
            if edge != nil { NessaEdgeTabs(items: ProjectPlaces.items(tabs), selection: selection) }
          }
      }
    } else {
      content
    }
  }
}

/// One of those places. The coordinator is a chat, so it is a screen of its own with the same
/// places around it.
struct ProjectPages<Page: View>: View {
  let name: String
  let tabs: [ProjectPageTab]
  let tab: ProjectPageTab
  let turn: NessaPageTurn
  let onSelect: (ProjectPageTab?) -> Void
  @ViewBuilder let page: (ProjectPageTab) -> Page

  var body: some View {
    let selection = Binding<ProjectPageTab?>(get: { tab }, set: onSelect)
    NessaBarEdgeReader { edge in
      // The edge has room for icons only, so the title says which place this is.
      NessaScreenFrame(name, detail: edge == nil ? nil : tab.title) {
        EmptyView()
      } content: {
        VStack(spacing: NessaSpacing.xs) {
          if edge == nil { ProjectPlacesRow(tabs: tabs, selection: selection) }
          page(tab)
            .id(tab)
            .environment(\.nessaEmbedded, true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .nessaPageSwipe(ProjectPlaces.items(tabs), selection: selection, turn: turn)
        }
      }
      .toolbar {
        if edge != nil { NessaEdgeTabs(items: ProjectPlaces.items(tabs), selection: selection) }
      }
    }
  }
}
