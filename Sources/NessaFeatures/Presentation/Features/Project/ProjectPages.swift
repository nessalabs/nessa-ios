import NessaDesignSystem
import SwiftUI

/// A project on a phone: its places as one row of icons, and the chosen one under it. On an
/// opened Duo the places stand on the right edge instead, and each fills the list's column.
struct ProjectPages<Page: View>: View {
  let name: String
  let tabs: [ProjectPageTab]
  @Binding var tab: ProjectPageTab
  @ViewBuilder let page: (ProjectPageTab) -> Page
  @Environment(\.nessaMetrics) private var metrics

  var body: some View {
    NessaScreenFrame(name) {
      EmptyView()
    } content: {
      VStack(spacing: NessaSpacing.xs) {
        NessaProjectTabs(
          items: tabs.map { .init(id: $0, title: $0.title, icon: $0.icon) }, selection: $tab
        )
        .padding(.horizontal, metrics.pageMargin)
        page(tab)
          .id(tab)
          .environment(\.nessaEmbedded, true)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
  }
}
