import NessaDesignSystem
import SwiftUI

/// A project's places on a phone, as one row of icons: its coordinator first, then its chats
/// and the rest. On an opened Duo they stand on the right edge instead.
struct ProjectPlacesRow: View {
  let tabs: [ProjectPageTab]
  /// Nil is the coordinator.
  @Binding var selection: ProjectPageTab?
  @Environment(\.nessaMetrics) private var metrics

  var body: some View {
    NessaProjectTabs(items: items, selection: $selection)
      .padding(.horizontal, metrics.pageMargin)
  }

  private var items: [NessaProjectTabs<ProjectPageTab?>.Item] {
    var items = [
      NessaProjectTabs<ProjectPageTab?>.Item(id: nil, title: "Coordinator", icon: .chat)
    ]
    for tab in tabs {
      items.append(.init(id: tab, title: tab.title, icon: tab == .threads ? .chats : tab.icon))
    }
    return items
  }
}

/// One of those places under the row, on a phone. The coordinator is a chat, so it is a screen
/// of its own with the same row at its top.
struct ProjectPages<Page: View>: View {
  let name: String
  let tabs: [ProjectPageTab]
  let tab: ProjectPageTab
  let onSelect: (ProjectPageTab?) -> Void
  @ViewBuilder let page: (ProjectPageTab) -> Page

  var body: some View {
    NessaScreenFrame(name) {
      EmptyView()
    } content: {
      VStack(spacing: NessaSpacing.xs) {
        ProjectPlacesRow(tabs: tabs, selection: Binding(get: { tab }, set: onSelect))
        page(tab)
          .id(tab)
          .environment(\.nessaEmbedded, true)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
  }
}
