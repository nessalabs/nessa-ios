import Foundation

/// Navigation titles for screens whose bar draws its own header (or none at all). The system
/// still reads the title for the back button's long-press history menu, so every screen in the
/// stack names itself even where the bar never shows the name.
enum NessaScreenTitle {
  /// The stack's root: its bar is hidden, but screens opened from it list it as "Home".
  static let home = "Home"
  static let chatFallback = "Chat"
  static let taskFallback = "Task"

  /// A chat's title as its header shows it, or a plain word while its name is still empty.
  static func chat(_ name: String) -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? chatFallback : trimmed
  }

  /// A task's title once it is known, or a plain word while it loads.
  static func task(_ task: NessaTask?) -> String {
    let title = task?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return title.isEmpty ? taskFallback : title
  }
}
