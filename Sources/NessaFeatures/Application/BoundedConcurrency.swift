import Foundation

/// Runs work over many items with no more than `limit` of them in flight at once, so reading
/// a whole project's chats doesn't fan out one request per chat at the same moment.
enum BoundedConcurrency {
  static func forEach<Item: Sendable>(
    _ items: [Item], limit: Int, _ body: @escaping @Sendable (Item) async -> Void
  ) async {
    let width = max(1, limit)
    await withTaskGroup(of: Void.self) { group in
      var next = items.makeIterator()
      for _ in 0..<width {
        guard let item = next.next() else { break }
        group.addTask { await body(item) }
      }
      while await group.next() != nil {
        guard !Task.isCancelled, let item = next.next() else { continue }
        group.addTask { await body(item) }
      }
    }
  }
}
