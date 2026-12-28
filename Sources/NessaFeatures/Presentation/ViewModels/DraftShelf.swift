import Foundation

/// The unsent messages of one computer. Words are saved as they are typed, so leaving a chat or
/// closing the app loses none; attachments are kept while the app runs.
@MainActor final class DraftShelf {
  struct Draft: Equatable {
    var text = ""
    var attachments: [DraftAttachment] = []
  }
  private let preferences: any ChatPreferences
  /// Where the words are saved, known once the computer is.
  private var key: String?
  private var texts: [String: String] = [:]
  private var attachments: [String: [DraftAttachment]] = [:]

  init(preferences: any ChatPreferences) { self.preferences = preferences }

  /// The shelf's name for a project's composer, whose message starts a new chat.
  static func newChat(in channel: String) -> String { "new:" + channel }

  /// Reads the drafts saved under `key`. Words typed before it was known are kept.
  func open(_ key: String) {
    guard key != self.key else { return }
    let early = self.key == nil ? texts : [:]
    self.key = key
    texts = (preferences.mapping(forKey: key) ?? [:]).merging(early) { _, typed in typed }
    if !early.isEmpty { save() }
  }

  func draft(_ id: String) -> Draft {
    Draft(text: texts[id] ?? "", attachments: attachments[id] ?? [])
  }

  func keep(_ draft: Draft, for id: String) {
    attachments[id] = draft.attachments.isEmpty ? nil : draft.attachments
    let text = draft.text.isEmpty ? nil : draft.text
    guard texts[id] != text else { return }
    texts[id] = text
    save()
  }

  func remove(_ id: String) { keep(Draft(), for: id) }

  private func save() {
    guard let key else { return }
    if texts.isEmpty { preferences.remove(forKey: key) } else { preferences.save(texts, forKey: key) }
  }
}
