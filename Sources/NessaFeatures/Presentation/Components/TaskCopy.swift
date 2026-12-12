import Foundation

/// What the task screens call statuses, priorities, tabs, timeline events and refusals. The
/// domain names them; the words live here.
extension NessaTaskStatus {
  var title: String {
    switch self {
    case .backlog: "Backlog"
    case .todo: "To do"
    case .working: "Working"
    case .review: "In review"
    case .done: "Done"
    case .canceled: "Canceled"
    }
  }
}

extension NessaTaskPriority {
  var title: String {
    switch self {
    case .none: "No priority"
    case .urgent: "Urgent"
    case .high: "High"
    case .medium: "Medium"
    case .low: "Low"
    }
  }
}

extension NessaTaskActivityFilter {
  var title: String {
    switch self {
    case .comments: "Comments"
    case .all: "All activity"
    }
  }

  /// The quiet line shown when nothing passes the filter.
  var emptyText: String {
    switch self {
    case .comments: "No comments yet."
    case .all: "No activity yet."
    }
  }
}

extension NessaTaskTab {
  var title: String {
    switch self {
    case .active: "Active"
    case .backlog: "Backlog"
    case .done: "Done"
    case .all: "All"
    }
  }
}

extension NessaTaskEvent {
  /// One quiet line after the author's name, e.g. "moved to In review". `name` resolves a
  /// conversation id to what the person calls it.
  func summary(name: (String) -> String) -> String {
    switch change {
    case .opened: return "created this"
    case .statusChanged:
      guard let status = to.flatMap(NessaTaskStatus.init(rawValue:)) else { return "moved it" }
      switch status {
      case .working: return "started working"
      case .done: return "marked it done"
      case .canceled: return "canceled it"
      default: return "moved to \(status.title)"
      }
    case .priorityChanged:
      let priority = to.flatMap(NessaTaskPriority.init(rawValue:)) ?? NessaTaskPriority.none
      return priority == .none ? "removed the priority" : "set priority to \(priority.title)"
    case .titleChanged: return "renamed it to “\(to ?? "")”"
    case .descriptionChanged: return "edited the description"
    case .labelsChanged:
      return toLabels.isEmpty
        ? "removed the labels" : "labeled it \(toLabels.joined(separator: ", "))"
    case .parentChanged: return "moved it under another task"
    case .handedTo:
      return threadID.map { "handed the lead to \(name($0))" } ?? "handed off the lead"
    case .leadRemoved: return "released the lead"
    case .helperAdded: return threadID.map { "added \(name($0)) to help" } ?? "added a helper"
    case .helperRemoved: return threadID.map { "removed \(name($0))" } ?? "removed a helper"
    case .linked: return "linked \(to ?? "an outside item")"
    case .unlinked: return "unlinked \(from ?? "an outside item")"
    case .subIssueOpened:
      return childNumber.map { "opened #\($0) under this" } ?? "opened a sub-task"
    }
  }
}

enum TaskCopy {
  static let unsupported = "Tasks need a newer Nessa on your Mac."
  static let disconnected = "Your Mac isn't connected."
  static let stopped = "Tasks stopped updating. They'll catch up when your Mac reconnects."

  /// Why a task request failed, in the person's words.
  static func message(_ error: any Error) -> String {
    if let refusal = error as? NessaTaskRefusal { return sentence(refusal.reason) }
    if let gateway = error as? NessaGatewayError, gateway == .disconnected { return disconnected }
    return (error as? LocalizedError)?.errorDescription ?? "Something went wrong."
  }

  static func sentence(_ reason: NessaTaskRefusal.Reason) -> String {
    switch reason {
    case .stale: "It changed since you last saw it. It's back where it is now."
    case .statusMove: "That move isn't possible from where it is."
    case .closed: "It's closed."
    case .mirrored: "GitHub owns that."
    case .notPermitted: "You no longer have this project."
    case .notFound: "That task is gone."
    case .unavailable: "Your Mac couldn't read its tasks."
    case .unsupported: unsupported
    case .phoneOutdated: "This task needs a newer Nessa on this phone."
    case .invalid: "That couldn't be sent. Check it and try again."
    case .unanswered: "Your Mac didn't answer. Nothing was changed."
    case .other: "Your Mac refused the change."
    }
  }
}
