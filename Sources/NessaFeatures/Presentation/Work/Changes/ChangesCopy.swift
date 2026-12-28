import Foundation

/// What the review screens say in words.
enum ChangesCopy {
  static func reason(_ error: any Error) -> String {
    switch (error as? WorkRefusal)?.code {
    case "changes_git_unavailable": "Install Git 2.44 or newer on your computer to see changes here."
    case "changes_git_failed": "Git couldn’t read this folder on your computer."
    case "session_not_found": "This chat is no longer on your computer."
    default: WorkCopy.reason(error)
    }
  }

  /// Why a list has no files to show; `nil` where it has some.
  static func empty(_ list: ChangeList) -> String? {
    switch list.state {
    case .ready: list.files.isEmpty ? "No changes yet" : nil
    case .moved: "The files are changing right now. Try again in a moment."
    case .notRepository: "This chat’s folder isn’t kept in Git, so there is nothing to compare."
    case .elsewhere: "This chat works on another computer."
    case .folderMissing: "This chat’s folder is no longer on your computer."
    }
  }

  static func compared(_ list: ChangeList?) -> String? {
    guard let list, let branch = list.branch else { return list?.repository }
    return list.base.map { $0 == branch ? branch : "\(branch) against \($0)" } ?? branch
  }

  static func send(_ notes: Int) -> String {
    switch notes {
    case 0: "Send"
    case 1: "Send 1 note"
    default: "Send \(notes) notes"
    }
  }
}
