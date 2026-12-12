import Foundation
import Observation

/// A project's Artifacts page: the project's chats read a few at a time through its computer's
/// store, and the artifacts they hold, rebuilt only when one of those chats changes.
@MainActor
@Observable
final class ProjectArtifactsModel {
  /// What the list depends on for one chat. The list is rebuilt only when one of these changes.
  struct Chat: Equatable {
    let id: String
    let updatedAtMs: Double
    let title: String
    /// The store holds a view of the chat, live or read.
    let loaded: Bool
    /// The store would read the chat: none read yet, or only one older than its last change.
    let needsRead: Bool
  }

  /// Chats read at once, and the most recent chats read at all.
  static let readWidth = 4
  static let readLimit = 50

  private let store: MessagesViewModel
  private let channel: NessaChannel
  let reads: BoundedReadQueue<String>
  private(set) var sections: [ProjectArtifactSection] = []
  @ObservationIgnored private var chats: [Chat]?

  init(store: MessagesViewModel, channel: NessaChannel) {
    self.store = store
    self.channel = channel
    reads = BoundedReadQueue(width: Self.readWidth) { [weak store] id in
      await store?.loadPreview(id)
    }
  }

  /// What the list depends on now. Cheap: it reads the store's rows and flags, no history.
  func currentChats() -> [Chat] {
    store.conversations(inChannel: channel.id).prefix(Self.readLimit).map { chat in
      let loaded: Bool =
        switch store.previewState(for: chat.id) {
        case .available, .empty: true
        case .loading, .unavailable: false
        }
      return Chat(
        id: chat.id, updatedAtMs: chat.updatedAtMs, title: store.chatName(chat.id),
        loaded: loaded, needsRead: store.previewNeedsRead(chat.id))
    }
  }

  /// Rebuilds the list when `chats` differ from the last ones, and queues every chat that
  /// needs reading, including chats that appeared since.
  func update(_ chats: [Chat], now: Date = .now) {
    guard chats != self.chats else { return }
    self.chats = chats
    let rows = Dictionary(
      store.conversations(inChannel: channel.id).map { ($0.id, $0) },
      uniquingKeysWith: { first, _ in first })
    let sources = chats.compactMap { chat -> ProjectArtifacts.Source? in
      guard let row = rows[chat.id] else { return nil }
      let view: NessaConversationView? =
        if case .available(let view) = store.previewState(for: chat.id) { view } else { nil }
      return .init(conversation: row, title: chat.title, view: view)
    }
    sections = ProjectArtifacts.sections(ProjectArtifacts.collect(sources), now: now)
    reads.enqueue(chats.filter(\.needsRead).map(\.id))
  }
}
