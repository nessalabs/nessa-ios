import Foundation

/// A repository that reads a chat's turns before a point, a page at a time
/// (`conversation.readEarlier`).
public protocol EarlierTurnsReading: Sendable {
  /// The turns just before `before` (after `after`, when given), oldest first. Nil when the
  /// gateway will not read before that point: its history is not the one the point came from.
  func readEarlier(
    _ conversationID: String, before: NessaConversationPoint, after: NessaConversationPoint?
  ) async throws -> NessaEarlierPage?
}

extension MessagingService {
  /// Runs one read `EarlierPaging` asked for: a page, or every page of a gap, oldest first.
  public func answer(_ read: EarlierPaging.Read, in conversationID: String) async
    -> EarlierPaging.Answer
  {
    guard let reader = repository as? any EarlierTurnsReading else { return .refused }
    do {
      switch read {
      case .page(let before, _):
        guard let page = try await reader.readEarlier(conversationID, before: before, after: nil)
        else { return .refused }
        return .pages([page])
      case .gap(let after, let before):
        var pages: [NessaEarlierPage] = []
        var point = before
        while true {
          guard
            let page = try await reader.readEarlier(conversationID, before: point, after: after)
          else { return .refused }
          pages.insert(page, at: 0)
          guard page.more, let first = page.messages.first else { break }
          let next = NessaConversationPoint(startOf: first)
          // A page that does not move back would be read forever.
          guard next != point else { return .failed }
          point = next
        }
        return .pages(pages)
      }
    } catch {
      return .failed
    }
  }
}
