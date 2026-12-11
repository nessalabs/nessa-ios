import Foundation

/// The live task feeds of one connection, owned by the socket actor. A frame can arrive before
/// its subscribe answer has named the feed, so a few unclaimed frames wait for it.
struct GatewayTaskFeeds {
  typealias Stream = AsyncThrowingStream<[NessaTask], Error>
  private var live: [String: Stream.Continuation] = [:]
  private var unclaimed: [(id: String, name: String, payload: Data)] = []
  /// The most frames held for a feed not yet named; past it the oldest go.
  private static let unclaimedLimit = 32

  static let events: Set<String> = [
    "issue.changed", "issue.subscriptionEnded", "issue.counts", "issue.sourceChanged",
    "issue.githubChanged",
  ]

  var isEmpty: Bool { live.isEmpty }

  /// Starts delivering `id`'s frames, the ones that came early first.
  mutating func register(_ id: String, continuation: Stream.Continuation) {
    live[id] = continuation
    let early = unclaimed.filter { $0.id == id }
    unclaimed.removeAll { $0.id == id }
    for frame in early { _ = receive(frame.name, payload: frame.payload) }
  }

  mutating func remove(_ id: String) {
    live.removeValue(forKey: id)
    unclaimed.removeAll { $0.id == id }
  }

  mutating func finishAll(_ error: Error) {
    let feeds = live.values
    live.removeAll()
    unclaimed.removeAll()
    for feed in feeds { feed.finish(throwing: error) }
  }

  /// False for an event that is not a task feed's. A malformed frame ends only its own feed.
  mutating func receive(_ name: String, payload: Data) -> Bool {
    guard Self.events.contains(name) else { return false }
    struct Identity: Decodable { let subscriptionId: String }
    guard let identity = try? JSONDecoder().decode(Identity.self, from: payload) else {
      return true
    }
    guard let feed = live[identity.subscriptionId] else {
      unclaimed.append((identity.subscriptionId, name, payload))
      if unclaimed.count > Self.unclaimedLimit { unclaimed.removeFirst() }
      return true
    }
    switch name {
    case "issue.changed":
      struct Changed: Decodable { let issues: [Lossy<IssueCardDTO>] }
      do {
        let frame = try JSONDecoder().decode(Changed.self, from: payload)
        // A card this build cannot read is left out; the rest of the frame still applies.
        let tasks = frame.issues.tasks
        if !tasks.isEmpty { feed.yield(tasks) }
      } catch {
        live.removeValue(forKey: identity.subscriptionId)
        feed.finish(throwing: NessaGatewayError.invalidFrame)
      }
    case "issue.subscriptionEnded":
      struct Ended: Decodable { let code: String? }
      let code = (try? JSONDecoder().decode(Ended.self, from: payload))?.code
      live.removeValue(forKey: identity.subscriptionId)
      feed.finish(throwing: NessaTaskRefusal(code: code ?? "issues_unavailable"))
    default:
      // Counts, sources and GitHub notices: the phone shows none of them yet.
      break
    }
    return true
  }
}
