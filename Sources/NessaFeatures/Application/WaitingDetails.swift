import Foundation

/// What each thing waiting on the person asks (a review, a question), read once per thing. A view
/// lists them by key alone, and a key is new for every one opened, so one read once never
/// changes: a chat's every later view (each streamed reply is one) reuses it rather than reading
/// it again. A read that failed is tried again only after `retryAfter`, so one that can't be read
/// is not read on every frame, yet one a dropped connection cut off still shows.
actor WaitingDetails<Detail: Sendable> {
  private enum Entry {
    case reading(Task<Detail?, Never>)
    case read(Detail)
    case failed(at: Date)
  }
  private struct Key: Hashable {
    let chat: String
    let name: String
  }
  private var entries: [Key: Entry] = [:]
  private let retryAfter: TimeInterval
  init(retryAfter: TimeInterval = 5) { self.retryAfter = retryAfter }

  /// What the things `chat` lists by `names` ask, in that order. One that could not be read is
  /// left out: the chat still shows, without its card.
  func resolve(
    _ names: [String], in chat: String, read: @escaping @Sendable (String) async throws -> Detail
  ) async -> [Detail] {
    let listed = Set(names)
    // One the chat no longer lists was answered or withdrawn.
    for key in entries.keys where key.chat == chat && !listed.contains(key.name) {
      entries.removeValue(forKey: key)
    }
    var details: [Detail] = []
    for name in names {
      if let detail = await detail(Key(chat: chat, name: name), read: read) {
        details.append(detail)
      }
    }
    return details
  }

  private func detail(_ key: Key, read: @escaping @Sendable (String) async throws -> Detail)
    async -> Detail?
  {
    switch entries[key] {
    case .read(let detail): return detail
    case .reading(let task): return await task.value
    case .failed(let at) where Date().timeIntervalSince(at) < retryAfter: return nil
    case .failed, nil: break
    }
    let task = Task { try? await read(key.name) }
    entries[key] = .reading(task)
    let detail = await task.value
    // Left alone if the chat stopped listing it meanwhile.
    if case .reading = entries[key] {
      entries[key] = detail.map(Entry.read) ?? .failed(at: Date())
    }
    return detail
  }
}
