import Foundation

public struct ConversationMessage: Identifiable, Equatable, Sendable {
  public enum Content: Equatable, Sendable {
    case text(String)
    case photos([NessaStoredAttachment])
    case file(NessaFileAttachment)
  }
  /// Its name in this snapshot; also one of its anchors, so it can be saved.
  public let id: String
  /// Every name a saved reaction or reply link may know it by, oldest first: gateway terms
  /// only (`execution:offset` for the agent's text, `execution:user` and the like for the
  /// person's), one per part or try it shows.
  public let anchors: [String]
  /// The row it is shown in.
  public let turnID: String
  public let author: String
  public let outgoing: Bool
  public let content: Content
  public var summary: String {
    switch content {
    case .text(let text): text
    case .photos(let images): images.count == 1 ? "Photo" : "\(images.count) photos"
    case .file(let file): file.name
    }
  }
  public init(
    id: String, anchors: [String]? = nil, turnID: String, author: String, outgoing: Bool,
    content: Content
  ) {
    self.id = id
    self.anchors = anchors ?? [id]
    self.turnID = turnID
    self.author = author
    self.outgoing = outgoing
    self.content = content
  }
  public var reply: MessageReply { MessageReply(id: id, author: author, text: summary) }
}

/// Resolve reply relationships once per conversation snapshot, independently of rendering.
public struct ConversationReplies: Sendable {
  public let messages: [ConversationMessage]
  private let byID: [String: ConversationMessage]
  private let byTurn: [String: [ConversationMessage]]
  private let targets: [String: String]
  private let roots: [String: String]
  private let threads: [String: [ConversationMessage]]
  private let counts: [String: Int]

  /// `savedTargets` maps a turn's execution to the anchor of the message it replies to.
  public init(turns: [NessaTurn], targets savedTargets: [String: String], agentName: String) {
    var messages: [ConversationMessage] = []
    // What each shown row replies to, read under any of its tries.
    var targets: [String: String] = [:]
    // A message that joined a turn is still replied to, and replies, as itself.
    let said = turns.flatMap { [$0] + $0.joined }
    for turn in said {
      if let target = turn.executions.lazy.compactMap({ savedTargets[$0] }).first {
        targets[turn.id] = target
      }
    }
    func person(_ suffix: String, _ turn: NessaTurn, _ content: ConversationMessage.Content)
      -> ConversationMessage
    {
      ConversationMessage(
        id: turn.id + suffix, anchors: turn.executions.map { $0 + suffix }, turnID: turn.id,
        author: "You", outgoing: true, content: content)
    }
    func addPerson(_ turn: NessaTurn) {
      var userText = turn.userText
      if let context = MessageReply.splitContext(userText) {
        if targets[turn.id] == nil {
          // Migrate only unambiguous quotes produced by the earlier reply UI.
          let candidates = messages.filter { String($0.summary.prefix(500)) == context.quote }
          if candidates.count == 1 { targets[turn.id] = candidates[0].id }
        }
        if targets[turn.id] != nil { userText = context.body }
      }
      if let images = turn.attachments, !images.isEmpty {
        messages.append(person(":photos", turn, .photos(images)))
      }
      for (index, file) in (turn.files ?? []).enumerated() {
        messages.append(person(":file:\(index)", turn, .file(file)))
      }
      for (index, file) in (turn.uploads ?? []).enumerated() {
        messages.append(
          person(
            ":upload:\(index)", turn,
            .file(NessaFileAttachment(held: file))))
      }
      if !userText.isEmpty { messages.append(person(":user", turn, .text(userText))) }
    }
    for turn in turns {
      addPerson(turn)
      for entry in turn.entries {
        switch entry {
        case .message(let fragment):
          messages.append(
            ConversationMessage(
              id: fragment.id, anchors: fragment.anchors, turnID: turn.id, author: agentName,
              outgoing: false, content: .text(fragment.text)))
        case .joined(let message): addPerson(message)
        case .steps: break
        }
      }
    }
    // Every anchor finds the message showing it; the oldest message wins a shared anchor.
    var byID: [String: ConversationMessage] = [:]
    for message in messages {
      for anchor in [message.id] + message.anchors where byID[anchor] == nil {
        byID[anchor] = message
      }
    }
    for turn in said {
      if let target = targets[turn.id], byID[target] == nil,
        let context = MessageReply.splitContext(turn.userText)
      {
        let outgoing =
          target.hasSuffix(":user") || target.hasSuffix(":photos")
          || (target.contains(":file:") || target.contains(":upload:"))
        byID[target] = ConversationMessage(
          id: target, turnID: "", author: outgoing ? "You" : agentName,
          outgoing: outgoing, content: .text(context.quote))
      }
    }
    // Each row's target, named as this snapshot names it.
    targets = targets.compactMapValues { byID[$0]?.id }
    var roots: [String: String] = [:]
    for message in messages {
      var cursor = message.id
      var visited: Set<String> = [cursor]
      while let current = byID[cursor], let target = targets[current.turnID], byID[target] != nil {
        guard visited.insert(target).inserted else { break }
        if let cached = roots[target] {
          cursor = cached
          break
        }
        cursor = target
      }
      roots[message.id] = cursor
    }
    var threads: [String: [ConversationMessage]] = [:]
    var replyTurns: [String: Set<String>] = [:]
    for message in messages {
      guard let root = roots[message.id], root != message.id else { continue }
      threads[root, default: []].append(message)
      replyTurns[root, default: []].insert(message.turnID)
    }
    self.messages = messages
    self.byID = byID
    self.byTurn = Dictionary(grouping: messages, by: \.turnID)
    self.targets = targets
    self.roots = roots
    self.threads = threads
    self.counts = replyTurns.mapValues(\.count)
  }

  /// The message an anchor or snapshot name stands for.
  public func message(_ id: String) -> ConversationMessage? { byID[id] }
  private func name(_ id: String) -> String { byID[id]?.id ?? id }
  public func messages(in turn: String) -> [ConversationMessage] { byTurn[turn] ?? [] }
  public func parent(of message: ConversationMessage) -> ConversationMessage? {
    guard let target = targets[message.turnID] else { return nil }
    return byID[target]
  }
  public func root(for id: String) -> ConversationMessage? {
    byID[roots[name(id)] ?? name(id)]
  }
  public func replies(to id: String) -> [ConversationMessage] {
    threads[roots[name(id)] ?? name(id)] ?? []
  }
  public func count(for id: String) -> Int { counts[name(id)] ?? 0 }
}
