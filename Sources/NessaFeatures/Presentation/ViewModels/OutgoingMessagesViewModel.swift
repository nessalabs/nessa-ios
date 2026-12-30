import Foundation

/// Messages this phone sent that their chat doesn't show yet. A message appears in its chat the
/// moment it is sent, even before the gateway has made the chat, and stays there marked
/// "Couldn't send" if it doesn't get through, so a slow or failed send never holds the composer.
///
/// It owns only what the transcript can't know yet. A message leaves as soon as the gateway
/// takes it; from then on the transcript, and the pending rows for an unconfirmed send, own it.
@Observable
@MainActor final class OutgoingMessagesViewModel {
  struct Message: Identifiable, Equatable {
    let id = UUID()
    /// The Mac it goes to, by its stable entry rather than its gateway id, which a Mac still
    /// connecting learns only after the message is sent; `nil` for the fallback session.
    let entry: GatewayEntryKey?
    let conversationID: String
    let text: String
    let attachments: [DraftAttachment]
    let reply: MessageReply?
    /// Kept across a retry unless the gateway refused it, since a refused request id stays
    /// refused; any other failure may have landed and is settled under the same identity.
    var identity = MessageCommandIdentity()
    /// This identity has been sent at least once, so the next try settles it first.
    var attempted = false
    var state = State.sending
  }
  enum State: Equatable {
    case sending
    /// With the reason in plain words, when there is one.
    case failed(String?)
  }
  private struct ScopeKey: Hashable {
    let entry: GatewayEntryKey?
    let conversationID: String
  }

  struct ReturnedKey: Hashable {
    let entry: GatewayEntryKey?
    let channel: String
  }

  private(set) var messages: [Message] = []
  /// Chats started here that the gateway hasn't made yet, with how each starts.
  private var unmade: [ScopeKey: WorkStart] = [:]
  /// The turn each delivered message became, so its row in the chat keeps one identity as the
  /// transcript takes it over and doesn't rise in a second time.
  private(set) var delivered: [String: UUID] = [:]
  /// First messages of chats that couldn't be made and are no longer on screen, handed back to
  /// the composer they came from (keyed by Mac entry + channel, "" for none) so they are never
  /// stranded.
  private(set) var returned: [ReturnedKey: HomeFirstMessage] = [:]
  /// How many screens show each chat now: one opened over itself counts twice.
  @ObservationIgnored private var onScreen: [ScopeKey: Int] = [:]
  /// What to do once the gateway has made a chat started here, such as remembering its Mac.
  @ObservationIgnored private var madeHandlers: [ScopeKey: @MainActor () -> Void] = [:]

  /// Starts a chat for `first` and returns its id, so the chat can open straight away; the
  /// chat is made and the message sent behind it.
  /// `conversationID` names the chat to make (a project's coordinator), else a new one.
  /// `onMade` runs once the gateway has made the chat, never when it couldn't be made.
  func start(
    _ first: HomeFirstMessage, channel: String?, conversationID: String? = nil,
    agent: String? = nil, entry: GatewayEntryKey? = nil, store: MessagesViewModel,
    onMade: (@MainActor () -> Void)? = nil
  ) -> String {
    start(
      first, as: WorkStart(project: channel, agent: agent), conversationID: conversationID,
      entry: entry, store: store, onMade: onMade)
  }

  /// The same for a chat whose agent, model, freedom or branch was chosen.
  func start(
    _ first: HomeFirstMessage, as start: WorkStart, conversationID: String? = nil,
    entry: GatewayEntryKey? = nil, store: MessagesViewModel,
    onMade: (@MainActor () -> Void)? = nil
  ) -> String {
    let conversationID = conversationID ?? UUID().uuidString.lowercased()
    let key = ScopeKey(entry: entry, conversationID: conversationID)
    unmade[key] = start
    madeHandlers[key] = onMade
    enqueue(
      Message(
        entry: entry, conversationID: conversationID, text: first.text,
        attachments: first.attachments, reply: nil), store: store)
    return conversationID
  }

  func send(
    _ text: String, attachments: [DraftAttachment], reply: MessageReply?, to conversationID: String,
    entry: GatewayEntryKey? = nil, store: MessagesViewModel
  ) {
    enqueue(
      Message(
        entry: entry, conversationID: conversationID, text: text,
        attachments: attachments, reply: reply),
      store: store)
  }

  func retry(_ id: UUID, store: MessagesViewModel) {
    guard let index = messages.firstIndex(where: { $0.id == id }),
      case .failed = messages[index].state
    else { return }
    messages[index].state = .sending
    Task { await deliver(id, store: store) }
  }

  /// The message this phone sent as `execution`, once delivered or while still sending: the
  /// transcript can show the turn before the send returns, and the row must keep one identity
  /// through both, or the bubble is redrawn each time its identity changes.
  func sent(as execution: String) -> UUID? {
    delivered[execution] ?? messages.first { $0.identity.executionID == execution }?.id
  }

  /// The messages to draw in a chat: those whose turn it doesn't show yet.
  func messages(in conversationID: String, entry: GatewayEntryKey? = nil, shown turns: Set<String>)
    -> [Message]
  {
    messages.filter {
      $0.entry == entry && $0.conversationID == conversationID
        && !turns.contains($0.identity.executionID)
    }
  }

  /// A chat's screen came into view or left it. Leaving a chat that couldn't be made hands its
  /// message back to the composer it came from.
  func onScreen(_ conversationID: String, entry: GatewayEntryKey? = nil, _ visible: Bool) {
    let key = ScopeKey(entry: entry, conversationID: conversationID)
    if visible {
      onScreen[key, default: 0] += 1
    } else {
      let left = onScreen[key, default: 0] - 1
      onScreen[key] = left > 0 ? left : nil
      returnIfStranded(key)
    }
  }

  /// The Mac entries holding a first message handed back for the composer of `channel`, in a
  /// stable order (the fallback session, `nil`, first).
  func returnedEntries(channel: String?) -> [GatewayEntryKey?] {
    let channel = channel ?? ""
    return returned.keys.filter { $0.channel == channel }.map(\.entry).sorted {
      ($0?.description ?? "") < ($1?.description ?? "")
    }
  }

  /// Where a first message handed back was going: the one for `wanted` if there is one, else
  /// the first `among` accepts.
  func returnedKey(for wanted: ReturnedKey, among known: (ReturnedKey) -> Bool) -> ReturnedKey? {
    if returned[wanted] != nil { return wanted }
    return returned.keys.filter(known).min {
      ($0.entry?.description ?? "", $0.channel) < ($1.entry?.description ?? "", $1.channel)
    }
  }

  /// Takes back a first message whose chat couldn't be made, for the composer of `channel`.
  func takeReturned(channel: String?, entry: GatewayEntryKey? = nil) -> HomeFirstMessage? {
    returned.removeValue(forKey: ReturnedKey(entry: entry, channel: channel ?? ""))
  }

  /// The gateway hasn't made this chat yet: nothing else can be sent to it, and it has
  /// nothing to watch.
  func isUnmade(_ conversationID: String, entry: GatewayEntryKey? = nil) -> Bool {
    unmade[ScopeKey(entry: entry, conversationID: conversationID)] != nil
  }

  /// A message is in flight to this chat; the composer waits for it, as the gateway takes one
  /// send at a time.
  func isSending(in conversationID: String, entry: GatewayEntryKey? = nil) -> Bool {
    messages.contains {
      $0.entry == entry && $0.conversationID == conversationID && $0.state == .sending
    }
  }

  private func enqueue(_ message: Message, store: MessagesViewModel) {
    messages.append(message)
    Task { await deliver(message.id, store: store) }
  }

  private func deliver(_ id: UUID, store: MessagesViewModel) async {
    guard var message = messages.first(where: { $0.id == id }) else { return }
    let conversationID = message.conversationID
    let key = ScopeKey(entry: message.entry, conversationID: conversationID)
    if let chat = unmade[key] {
      let report = SendFailureReport()
      guard await make(conversationID, chat, store: store, report: report) else {
        fail(id, report.words ?? "This chat couldn’t be started.")
        returnIfStranded(key)
        return
      }
      unmade[key] = nil
      madeHandlers.removeValue(forKey: key)?()
    }
    let report = SendFailureReport()
    if !message.attempted {
      message.identity = message.identity.joining(store.takesJoining(conversationID))
      guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
      messages[index].identity = message.identity
    }
    let accepted =
      message.attempted
      ? await store.retrySend(
        message.text, attachments: message.attachments, reply: message.reply,
        to: conversationID, identity: message.identity, report: report)
      : await store.send(
        message.text, attachments: message.attachments, reply: message.reply,
        to: conversationID, identity: message.identity, report: report)
    guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
    if accepted {
      delivered[messages[index].identity.executionID] = id
      messages.remove(at: index)
      return
    }
    // Only a refusal spends the request: anything else may have landed, so the next try
    // settles this one first rather than sending a second.
    if report.refused {
      messages[index].identity = MessageCommandIdentity()
      messages[index].attempted = false
    } else {
      messages[index].attempted = true
    }
    fail(id, report.words)
  }

  /// Makes a chat started here, or finishes making one whose first try may have landed.
  private func make(
    _ conversationID: String, _ chat: WorkStart, store: MessagesViewModel, report: SendFailureReport
  ) async -> Bool {
    // An earlier try that landed after all: the chat is already listed.
    if store.views[conversationID] != nil
      || store.conversations.contains(where: { $0.id == conversationID })
    {
      return true
    }
    if let pending = store.pendingCreations.first(where: { $0.conversationID == conversationID }) {
      return await store.recoverCommand(pending.requestID, retry: true, report: report)
        == conversationID
    }
    return await store.create(chat, conversationID: conversationID, report: report)
      == conversationID
  }

  /// A chat that couldn't be made, with nobody looking at it, exists nowhere else: its message
  /// goes back to the composer it came from rather than being lost with it.
  private func returnIfStranded(_ key: ScopeKey) {
    guard let chat = unmade[key], onScreen[key] == nil,
      let message = messages.first(where: {
        $0.entry == key.entry && $0.conversationID == key.conversationID
      }),
      case .failed = message.state
    else { return }
    messages.removeAll {
      $0.entry == key.entry && $0.conversationID == key.conversationID
    }
    unmade[key] = nil
    madeHandlers[key] = nil
    returned[ReturnedKey(entry: key.entry, channel: chat.project ?? "")] = HomeFirstMessage(
      text: message.text, attachments: message.attachments)
  }

  private func fail(_ id: UUID, _ words: String?) {
    guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
    messages[index].state = .failed(words)
  }
}
