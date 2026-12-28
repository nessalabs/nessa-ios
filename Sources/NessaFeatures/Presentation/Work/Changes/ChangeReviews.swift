import Foundation
import Observation

/// Every review going on in the app, one for each chat. It lives as long as the app does, so
/// leaving a review and coming back finds it where it was.
@MainActor final class ChangeReviews {
  private struct Key: Hashable {
    let gateway: String
    let chat: String
  }
  private var reviews: [Key: ChangeReview] = [:]
  private var recent: [Key] = []
  private let marks: ReviewMarksShelf
  private let shelf: ChangeNotesShelf
  private static let kept = 8

  init(preferences: any ChatPreferences) {
    marks = ReviewMarksShelf(preferences: preferences)
    shelf = ChangeNotesShelf(preferences: preferences)
  }

  /// `port` is the computer's as it is connected now.
  func review(of chat: String, on gateway: String, port: (any ChangesGateway)?) -> ChangeReview {
    let key = Key(gateway: gateway, chat: chat)
    recent.removeAll { $0 == key }
    recent.append(key)
    if let review = reviews[key] {
      review.port = port
      return review
    }
    let review = ChangeReview(chat: chat, gateway: gateway, port: port, marks: marks, shelf: shelf)
    reviews[key] = review
    if recent.count > Self.kept { reviews[recent.removeFirst()] = nil }
    return review
  }
}

/// The reviewed marks, kept on this phone.
@Observable
@MainActor final class ReviewMarksShelf {
  private static let key = "nessa.changes.reviewed"
  private(set) var marks: ReviewMarks
  @ObservationIgnored private let preferences: any ChatPreferences

  init(preferences: any ChatPreferences) {
    self.preferences = preferences
    marks = ReviewMarks(preferences.strings(forKey: Self.key) ?? [])
  }

  func set(_ reviewed: Bool, _ files: [ChangedFile], root: String?, gateway: String) {
    marks.set(reviewed, files, root: root, gateway: gateway)
    preferences.save(marks.kept, forKey: Self.key)
  }
}

/// The notes not sent yet, kept on this phone as they are typed.
@MainActor final class ChangeNotesShelf {
  private static let key = "nessa.changes.notes"
  private let preferences: any ChatPreferences
  private var kept: [String: String]

  init(preferences: any ChatPreferences) {
    self.preferences = preferences
    kept = preferences.mapping(forKey: Self.key) ?? [:]
  }

  private func name(_ gateway: String, _ chat: String) -> String { gateway + "\u{1F}" + chat }

  func notes(gateway: String, chat: String) -> [ChangeNote] {
    guard let saved = kept[name(gateway, chat)] else { return [] }
    return (try? JSONDecoder().decode([ChangeNote].self, from: Data(saved.utf8))) ?? []
  }

  func keep(_ notes: [ChangeNote], gateway: String, chat: String) {
    let saved =
      notes.isEmpty
      ? nil : (try? JSONEncoder().encode(notes)).map { String(decoding: $0, as: UTF8.self) }
    guard kept[name(gateway, chat)] != saved else { return }
    kept[name(gateway, chat)] = saved
    preferences.save(kept, forKey: Self.key)
  }
}
