import Foundation

/// One line of the Tasks filter menu's first section: which tasks to show (Active, Backlog,
/// Done, All), with how many there are, the current one checked.
struct TaskTabChoice: Identifiable, Equatable {
  let tab: NessaTaskTab
  let count: Int
  let chosen: Bool
  var id: NessaTaskTab { tab }
  /// The menu line, e.g. "Active · 5".
  var title: String { "\(tab.title) · \(count)" }

  /// Every tab in order, each with its count (none counts as 0) and the selected one chosen.
  static func choices(counts: [NessaTaskTab: Int], selected: NessaTaskTab) -> [TaskTabChoice] {
    NessaTaskTab.allCases.map {
      TaskTabChoice(tab: $0, count: counts[$0] ?? 0, chosen: $0 == selected)
    }
  }

  /// Whether the filter button reads as on: a tab other than Active, or any other filter set.
  static func filtering(tab: NessaTaskTab, otherFilters: Bool) -> Bool {
    tab != .active || otherFilters
  }
}
