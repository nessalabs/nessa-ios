import Foundation

/// What a project's row says about its chats.
struct ProjectActivity: Equatable {
  var unread = false
  var waiting = false
  var latestMs: Double?
}

extension MessagesViewModel {
  /// Every project's activity by project id, read in one pass over the chats, so a list of
  /// projects never goes through all chats once per row.
  func projectActivity() -> [String: ProjectActivity] {
    let archived = Set(archivedChats)
    let unread = Set(unreadChats)
    var result: [String: ProjectActivity] = [:]
    for chat in visibleConversations {
      guard let project = chat.channelId, !archived.contains(chat.id) else { continue }
      var activity = result[project] ?? ProjectActivity()
      activity.unread = activity.unread || unread.contains(chat.id)
      activity.waiting = activity.waiting || waitingPermission(in: chat.id) != nil
      activity.latestMs = max(activity.latestMs ?? chat.updatedAtMs, chat.updatedAtMs)
      result[project] = activity
    }
    return result
  }
}
