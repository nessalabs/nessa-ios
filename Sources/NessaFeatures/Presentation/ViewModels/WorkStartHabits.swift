import Foundation

/// How the person last started a chat in each project of one computer.
@MainActor final class WorkStartHabits {
  private let preferences: any ChatPreferences
  /// Where they are saved, known once the computer is.
  private var key: String?

  init(preferences: any ChatPreferences) { self.preferences = preferences }

  func open(_ key: String) { self.key = key }

  /// A chat in no project has a habit of its own.
  func habit(in project: String?) -> WorkStartHabit {
    guard let name = name(project), let saved = preferences.mapping(forKey: name) else {
      return WorkStartHabit()
    }
    return WorkStartHabit(saved: saved)
  }

  func keep(_ habit: WorkStartHabit, in project: String?) {
    guard let name = name(project) else { return }
    preferences.save(habit.saved, forKey: name)
  }

  private func name(_ project: String?) -> String? { key.map { "\($0).\(project ?? "")" } }
}
