import Foundation

/// The Lock Screen's card of chats at work, as the app hands it to the widget that draws it.
public struct WorkCard: Codable, Hashable, Sendable {
  public struct Row: Codable, Hashable, Sendable, Identifiable {
    public enum State: String, Codable, Sendable { case waiting, working, finished, failed }
    public var id: String { gateway + "/" + chat }
    public let gateway: String
    public let chat: String
    public var agent: String?
    public var title: String
    public var state: State
    /// What it does now, or how it went.
    public var words: String
    /// When its turn began; nil once it is over.
    public var since: Date?
    public var additions = 0
    public var deletions = 0
    public init(
      gateway: String, chat: String, agent: String? = nil, title: String, state: State,
      words: String, since: Date? = nil
    ) {
      self.gateway = gateway
      self.chat = chat
      self.agent = agent
      self.title = title
      self.state = state
      self.words = words
      self.since = since
    }
  }
  /// How many rows the card has room for.
  public static let room = 3
  /// The phone refuses a card over 4 KB.
  private static let longest = 120

  public let rows: [Row]
  /// Chats beyond the rows.
  public let more: Int

  /// The chats that need the person first, then the working ones, then those that are over; each
  /// in the order given.
  public init(_ chats: [Row]) {
    let order: [Row.State] = [.waiting, .working, .failed, .finished]
    let sorted = order.flatMap { state in chats.filter { $0.state == state } }
    rows = sorted.prefix(Self.room).map { row in
      var row = row
      row.title = String(row.title.prefix(Self.longest))
      row.words = String(row.words.prefix(Self.longest))
      return row
    }
    more = max(0, sorted.count - Self.room)
  }
}

/// The address a row opens the app with.
public struct WorkCardLink: Equatable, Sendable {
  public let gateway: String
  public let chat: String
  private static let scheme = "nessa-work"
  public init(gateway: String, chat: String) {
    self.gateway = gateway
    self.chat = chat
  }
  public init?(_ url: URL) {
    guard url.scheme == Self.scheme,
      let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
      let gateway = items.first(where: { $0.name == "gateway" })?.value,
      let chat = items.first(where: { $0.name == "chat" })?.value
    else { return nil }
    self.init(gateway: gateway, chat: chat)
  }
  public var url: URL? {
    var parts = URLComponents()
    parts.scheme = Self.scheme
    parts.host = "chat"
    parts.queryItems = [
      URLQueryItem(name: "gateway", value: gateway), URLQueryItem(name: "chat", value: chat),
    ]
    return parts.url
  }
}

#if os(iOS)
  import ActivityKit

  public struct WorkCardAttributes: ActivityAttributes {
    public typealias ContentState = WorkCard
    public init() {}
  }
#endif
