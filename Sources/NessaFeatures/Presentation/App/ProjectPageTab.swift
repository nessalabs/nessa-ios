import Foundation
import NessaDesignSystem

/// A project's places: its chats and the rest of its work. Tasks and artifacts have tabs of their own.
enum ProjectPageTab: String, CaseIterable, Hashable, Sendable {
  case threads = "Chats"
  case files = "Files"
  case github = "GitHub"
  case terminals = "Terminal"
  case browser = "Browser"
  case handoffs = "Handoffs"

  var title: String { rawValue }

  var icon: NessaIconName {
    switch self {
    case .threads: .chats
    case .files: .folder
    case .github: .pull
    case .terminals: .terminal
    case .browser: .site
    case .handoffs: .handoff
    }
  }

  /// Whether this tab is a non-chat project place that starts empty on a wide workspace
  /// instead of showing the coordinator chat beside its list.
  var isNonChatPlace: Bool {
    self != .threads
  }

  /// Copy shown in `NessaEmptyPlace` when nothing has been opened in this project place yet.
  var emptyPlaceTitle: String {
    switch self {
    case .threads: "Open a chat"
    case .files: "Open a file"
    case .github: "Open a pull request or issue"
    case .terminals: "Open a terminal"
    case .browser: "Open a page"
    case .handoffs: "Open a handoff"
    }
  }

  /// The places a project shows, on the right edge of an opened Duo and in one row on a phone: only
  /// what its computer offers, and GitHub only where the project's folder is `linked` to a repository.
  static func workspaceSideTabs(work: ProjectWork, linked: Bool = true) -> [ProjectPageTab] {
    allCases.filter {
      switch $0 {
      case .threads: true
      case .files: work.files != nil
      case .github: work.github != nil && linked
      case .terminals: work.terminals != nil
      case .browser: work.browser != nil
      case .handoffs: work.handoffs != nil
      }
    }
  }

  /// The tab the page shows: the chosen one, or Chats once the computer stops offering it.
  static func shown(_ selected: ProjectPageTab, of tabs: [ProjectPageTab]) -> ProjectPageTab {
    tabs.contains(selected) ? selected : .threads
  }
}
