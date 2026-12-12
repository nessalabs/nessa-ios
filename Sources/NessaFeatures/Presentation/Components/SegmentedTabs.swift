import NessaDesignSystem
import SwiftUI

/// The design system's segmented control bound to a tab value instead of an index: a page's
/// tabs (Overview and Artifacts, Threads and Tasks) as one quiet strip.
struct SegmentedTabs<Tab: Hashable>: View {
  let tabs: [Tab]
  let title: (Tab) -> String
  @Binding var selection: Tab
  var accessibilityLabel = "Selection"

  var body: some View {
    MessagesSegmentedControl(
      labels: tabs.map(title),
      selectedIndex: Binding(
        get: { tabs.firstIndex(of: selection) ?? 0 },
        set: { index in
          guard tabs.indices.contains(index) else { return }
          selection = tabs[index]
        }
      ),
      accessibilityLabel: accessibilityLabel
    )
  }
}
