import Foundation

/// In-memory development adapter. It never opens a socket or stores credentials.
public actor MockRepository: MessagingRepository, AgentDirectory, ChannelDirectory,
  ConversationFollowing, ReviewNoticeSource, QuestionAnswering
{
  private var reviewListeners: [UUID: AsyncStream<WaitingReviews>.Continuation] = [:]
  /// Announces every review the fixture's chats hold, as the gateway does: the whole set,
  /// oldest chat first, at once on listening and again whenever a chat changes.
  public func waitingReviews() -> AsyncStream<WaitingReviews> {
    let (stream, continuation) = AsyncStream<WaitingReviews>.makeStream(
      bufferingPolicy: .bufferingNewest(1))
    guard connected else {
      continuation.finish()
      return stream
    }
    let token = UUID()
    continuation.onTermination = { [weak self] _ in
      Task { await self?.removeReviewListener(token) }
    }
    reviewListeners[token] = continuation
    continuation.yield(announcement)
    return stream
  }
  private func removeReviewListener(_ token: UUID) { reviewListeners.removeValue(forKey: token) }
  private var announcement: WaitingReviews {
    WaitingReviews(
      reviews: threads.values.sorted { updated($0.conversationId) < updated($1.conversationId) }
        .flatMap { view in
          view.permissions.map {
            WaitingReviews.Review(
              conversationId: view.conversationId, executionId: $0.executionId,
              permissionId: $0.permissionId, tool: $0.toolName,
              title: summaries.first { $0.id == view.conversationId }?.title)
          }
        })
  }
  private func updated(_ id: String) -> Double {
    summaries.first { $0.id == id }?.updatedAtMs ?? 0
  }
  private func announceReviews() {
    for listener in reviewListeners.values { listener.yield(announcement) }
  }
  private var feeds:
    [UUID: (String?, AsyncThrowingStream<ConversationUpdate, Error>.Continuation)] = [:]
  private var revisions: [String: Int] = [:]
  private let incarnation = UUID().uuidString
  public func follow(_ id: String?, after: ConversationCursor?) throws
    -> AsyncThrowingStream<ConversationUpdate, Error>
  {
    try requireConnection()
    if let id { _ = try read(id) }
    let token = UUID()
    let (stream, continuation) = AsyncThrowingStream<ConversationUpdate, Error>.makeStream(
      bufferingPolicy: .bufferingNewest(1))
    continuation.onTermination = { [weak self] _ in Task { await self?.removeFeed(token) } }
    feeds[token] = (id, continuation)
    publish(to: token)
    return stream
  }
  private func removeFeed(_ token: UUID) { feeds.removeValue(forKey: token) }
  private func publish(to token: UUID) {
    guard let (id, continuation) = feeds[token] else { return }
    if let id {
      guard let view = threads[id] else {
        continuation.finish(
          throwing: ConversationFeedEnded(code: "session_not_found"))
        feeds.removeValue(forKey: token)
        return
      }
      if let cursor = try? ConversationCursor(
        incarnation: incarnation, position: String(revisions[id] ?? 0))
      {
        continuation.yield(.view(cursor, view))
      }
    } else {
      // The inbox feed lists only unarchived chats, as the gateway's does.
      continuation.yield(
        .list(
          NessaConversationList(
            conversations: summaries.filter { !archived.contains($0.id) }, complete: true)))
    }
  }
  private func changed(_ id: String) {
    revisions[id, default: 0] += 1
    for token in Array(feeds.keys) where feeds[token]?.0 == nil || feeds[token]?.0 == id {
      publish(to: token)
    }
    announceReviews()
  }
  private var connected = false
  private var generation = 0
  private var images: [String: Data] = [:]
  public func imageData(for attachment: NessaStoredAttachment) throws -> Data? {
    try requireConnection()
    return images[attachment.digest]
  }
  private var summaries: [NessaConversation]
  private var threads: [String: NessaConversationView]
  private var archived: Set<String> = []
  private let profiles: [AgentProfile]
  /// The development channels the fixture made.
  public static let fixtureChannels = [
    NessaChannel(channelId: "ch_aaaaaaaaaa", name: "home", folder: "/Users/you/Home"),
    NessaChannel(channelId: "ch_bbbbbbbbbb", name: "travel", folder: "/Users/you/Travel"),
  ]
  public init(
    agents: [AgentProfile] = [
      AgentProfile(
        id: "nessa", displayName: "Nessa",
        prompt:
          "Development fixture: Help with everyday planning and ideas. Be thoughtful, clear, and ask before taking actions that need permission.",
        grantedAccess: ["This conversation (development fixture)"])
    ],
    richDecisions: Bool = false
  ) {
    self.profiles = agents
    let titles = [
      "Nessa", "Weekend plans", "A little inspiration", "Things to remember", "Dinner ideas",
      "Tomorrow", "A fresh start", "Reading list", "Travel notes", "Daily check-in", "Focus time",
      "Ideas",
    ]
    let richFixtures: [Int: (title: String, summary: String, doc: String, permission: (String) -> NessaPermission)] =
      richDecisions
      ? [
        0: (
          title: "Offline draft persistence",
          summary:
            "First messages started from Home or a project are currently held in memory while the chat is created. Should we journal them into PhoneOutbox?",
          doc: """
          ## Background
          When a user sends the first message from **Home** or a **Project**, the draft is passed through in-memory navigation while the gateway creates the conversation. If iOS terminates the app before creation finishes, the draft is lost.

          ## Recommendation
          Reuse `PhoneOutbox` as a single durable journal for both first-message handoffs and in-thread sends:
          - **Zero new storage formats** — leverages existing atomic writes, retry fences, and crash recovery.
          - **Consistent UX** — failed first sends surface the exact same retry affordance as normal messages.
          - **Low migration risk** — additive key in the outbox directory; no schema change on the gateway.
          """,
          permission: { id in
            let askJSON = #"""
            {
              "question": "How should offline drafts survive app termination?",
              "summary": "First messages from Home or a project are currently held only in memory.",
              "recommended": 0,
              "reason": "PhoneOutbox already handles atomic persistence, retry fences, and crash recovery without introducing a second storage layer.",
              "steps": [
                "Audited NessaHomeView and ChannelChatsView first-message handoff",
                "Checked PhoneOutboxFileStore crash recovery guarantees",
                "Confirmed no gateway schema changes are required"
              ],
              "choices": [
                {
                  "label": "Reuse PhoneOutbox",
                  "consequence": "Journals pending first messages alongside normal outbox items with unified retry UI.",
                  "undo": "easy",
                  "effort": "small",
                  "pros": ["Single crash-safe journal", "Zero new file formats"],
                  "cons": ["Adds one startup reconciliation pass"]
                },
                {
                  "label": "Dedicated draft file",
                  "consequence": "Writes a small JSON file in Application Support strictly for uncreated chats.",
                  "undo": "easy",
                  "effort": "medium",
                  "pros": ["Decoupled from outbox state machine"],
                  "cons": ["Duplicates cleanup and atomic write logic"]
                },
                {
                  "label": "Keep in-memory for now",
                  "consequence": "No disk I/O changes; drafts still clear if iOS kills the app mid-create.",
                  "undo": "easy",
                  "effort": "small",
                  "pros": ["Zero implementation risk today"],
                  "cons": ["Drafts can be lost on flaky networks"]
                }
              ]
            }
            """#
            return NessaPermission(
              review: String(repeating: "1", count: 32),
              executionId: "\(id)-7", permissionId: "decision-drafts",
              title: "How should offline drafts survive app termination?",
              toolName: "architecture",
              argumentsJson: askJSON,
              options: [
                NessaPermission.Option(
                  id: "reuse_outbox", label: "Reuse PhoneOutbox", effect: "allow"),
                NessaPermission.Option(
                  id: "dedicated_file", label: "Dedicated draft file", effect: "allow"),
                NessaPermission.Option(
                  id: "defer", label: "Keep in-memory for now", effect: "deny"),
              ])
          }
        ),
        1: (
          title: "Gateway scale verification",
          summary:
            "Bonjour discovery and network-path recovery passed all unit tests. Run the 90-second gateway burst-reconnect harness before merging?",
          doc: """
          ## What changed
          - `BonjourGatewayFinder` settles early once a desktop responds (~350ms) and no longer aborts on transient `.waiting` states.
          - `SystemRecoveryWait` monitors `NWPathMonitor` to wake immediately when Wi-Fi or cellular returns.
          - `DesktopLinking` tolerates up to 3 consecutive transient I/O errors during Mac approval polling.

          ## Verification plan
          Running the gateway scale harness locally exercises **burst reconnects under simulated packet loss** and confirms no session-lease leaks across rapid foreground/background transitions.
          """,
          permission: { id in
            let askJSON = #"""
            {
              "question": "Run the gateway scale suite before merging?",
              "summary": "Exercises burst reconnects under simulated packet loss locally (~90s).",
              "recommended": 0,
              "reason": "Unit tests passed, and the scale harness catches lease-drain races under real socket churn.",
              "steps": [
                "Ran all 494 Swift unit tests — passed",
                "Verified architecture and design-system gates"
              ],
              "command": "pnpm test:scale -- --only gateway --burst-reconnects",
              "choices": [
                {
                  "label": "Run scale suite",
                  "consequence": "Runs the local gateway stress harness for ~90 seconds before pushing.",
                  "undo": "easy",
                  "effort": "small",
                  "pros": ["Verifies reconnect burst stability"],
                  "cons": ["Adds ~90s before merge"]
                },
                {
                  "label": "Skip for now",
                  "consequence": "Proceeds without running the scale harness on this pass.",
                  "undo": "easy",
                  "effort": "small"
                }
              ]
            }
            """#
            return NessaPermission(
              review: String(repeating: "7", count: 32),
              executionId: "\(id)-7", permissionId: "fixture",
              title: "Run the gateway scale suite before merging?",
              toolName: "shell",
              argumentsJson: askJSON,
              options: [
                NessaPermission.Option(id: "allow_once", label: "Run scale suite", effect: "allow"),
                NessaPermission.Option(id: "reject", label: "Skip for now", effect: "deny"),
              ])
          }
        ),
        2: (
          title: "Project coordinator schema",
          summary:
            "Add a nullable coordinator_id column and index on conversations so each project can pin a persistent Coordinator thread alongside regular threads.",
          doc: """
          ## Goal
          Every project needs a first-class **Coordinator** conversation that users land in by default, while keeping individual task threads separate and browsable.

          ## Proposed Migration
          Add a nullable `coordinator_id` column and composite index on `(channel_id, coordinator_id)`:
          - **Backwards-compatible** — older iOS and desktop clients ignore the column safely.
          - **Instant lookup** — O(1) index scan when opening any project.
          - **Zero downtime** — additive DDL with no table rewrite or backfill lock.
          """,
          permission: { id in
            let askJSON = #"""
            {
              "question": "Apply schema migration for project coordinator threads?",
              "summary": "Additive nullable column + index on conversations for per-project coordinators.",
              "recommended": 0,
              "reason": "Staging first lets us verify live iOS project switching before touching production.",
              "steps": [
                "Verified DDL is additive and non-locking on SQLite & Postgres",
                "Confirmed older iOS builds ignore the new column"
              ],
              "command": "ALTER TABLE conversations ADD COLUMN coordinator_id TEXT;\nCREATE INDEX idx_conversations_coordinator ON conversations(channel_id, coordinator_id);",
              "choices": [
                {
                  "label": "Apply to staging first",
                  "consequence": "Runs the migration on staging so iOS and desktop can verify before production.",
                  "undo": "easy",
                  "effort": "small",
                  "pros": ["Zero production risk", "Validates live coordinator lookup"]
                },
                {
                  "label": "Approve for production",
                  "consequence": "Applies the additive migration directly in the next deploy.",
                  "undo": "costly",
                  "effort": "small",
                  "pros": ["Ships immediately"],
                  "cons": ["Skips staging verification"]
                },
                {
                  "label": "Hold off",
                  "consequence": "Keeps client-side fallback heuristic until the schema is ready.",
                  "undo": "easy",
                  "effort": "small"
                }
              ]
            }
            """#
            return NessaPermission(
              review: String(repeating: "2", count: 32),
              executionId: "\(id)-7", permissionId: "decision-migration",
              title: "Apply schema migration for project coordinator threads?",
              toolName: "migration",
              argumentsJson: askJSON,
              options: [
                NessaPermission.Option(
                  id: "staging_first", label: "Apply to staging first", effect: "allow"),
                NessaPermission.Option(
                  id: "apply_now", label: "Approve for production", effect: "allow"),
                NessaPermission.Option(id: "hold", label: "Hold off", effect: "deny"),
              ])
          }
        ),
        4: (
          title: "Remote relay fallback",
          summary:
            "Allow encrypted relay forwarding when your phone leaves local Wi-Fi so shared Mac transcripts stay reachable away from home.",
          doc: """
          ## Problem
          When your phone leaves your local Wi-Fi network, direct Bonjour connections to your Mac fail and transcript refreshes pause until you return home.

          ## Security Model
          - Traffic stays **end-to-end encrypted** with your Mac's pinned Ed25519 identity key.
          - The relay only forwards opaque ciphertext frames and cannot inspect transcripts or issue commands.
          - Fallback triggers only after local discovery fails for > 3 seconds.
          """,
          permission: { id in
            let askJSON = #"""
            {
              "question": "Enable encrypted relay fallback away from home Wi-Fi?",
              "summary": "Keeps your phone connected to your Mac over relay.nessalabs.ai when off LAN.",
              "recommended": 0,
              "reason": "Preserves end-to-end Ed25519 key pinning while keeping mobile chats responsive outside local Wi-Fi.",
              "steps": [
                "Verified Ed25519 desktop key pinning stays enforced over relay",
                "Measured 3s local-first timeout before relay dial"
              ],
              "choices": [
                {
                  "label": "Enable relay fallback",
                  "consequence": "Automatically dials relay.nessalabs.ai:443 when local Wi-Fi is unavailable.",
                  "undo": "easy",
                  "effort": "small",
                  "pros": ["Works on cellular and remote Wi-Fi", "End-to-end key pinned"]
                },
                {
                  "label": "Keep local Wi-Fi only",
                  "consequence": "Phone only connects to your Mac while on the same local network.",
                  "undo": "easy",
                  "effort": "small",
                  "pros": ["Zero external relay traffic"],
                  "cons": ["Offline when away from home"]
                }
              ]
            }
            """#
            return NessaPermission(
              review: String(repeating: "4", count: 32),
              executionId: "\(id)-7", permissionId: "decision-relay",
              title: "Enable encrypted relay fallback away from home Wi-Fi?",
              toolName: "security",
              argumentsJson: askJSON,
              options: [
                NessaPermission.Option(
                  id: "enable_relay", label: "Enable relay fallback", effect: "allow"),
                NessaPermission.Option(
                  id: "wifi_only", label: "Keep local Wi-Fi only", effect: "deny"),
              ])
          }
        ),
      ]
      : [:]
    let fixtureImage = MockAgentDetailsFixtures.image
    images[fixtureImage.digest] = MockAgentDetailsFixtures.imageData
    var summaries: [NessaConversation] = []
    var threads: [String: NessaConversationView] = [:]
    for (index, baseTitle) in titles.enumerated() {
      let id = String(format: "00000000-0000-4000-8000-%012d", index + 1)
      let rich = richFixtures[index]
      let title = rich?.title ?? baseTitle
      let previewText = rich?.summary ?? "Let’s make a little room for what matters today."
      var messages = (0..<8).map { turn in
        let isLast = turn == 7
        let replyText: String =
          if let rich, isLast {
            rich.doc
          } else if turn == 0 {
            "Of course. I’m here with you. What would you like to start with?"
          } else {
            "Let’s take it one step at a time. We can make a little room for what matters today."
          }
        return NessaTurn(
          executionId: "\(id)-\(turn)",
          userText: turn == 0
            ? "Hi Nessa, can we talk about \(title.lowercased())?"
            : "What else should I keep in mind?", status: "completed", error: nil,
          parts: [
            NessaPart(offset: 0, kind: "text", text: replyText, messageId: "reply-\(turn)")
          ])
      }
      messages[0].attachments = [fixtureImage]
      messages[0].files = [
        NessaFileAttachment(
          name: "Ideas.txt", mimeType: "text/plain",
          data: Data("A few ideas to explore together.\nDevelopment fixture.".utf8))
      ]
      let permissions: [NessaPermission] =
        if let rich {
          [rich.permission(id)]
        } else if !richDecisions && index == 1 {
          [Self.fixturePermission(id)]
        } else {
          []
        }
      threads[id] = NessaConversationView(
        conversationId: id, messages: messages,
        permissions: permissions, truncated: false,
        interactionViewError: nil, runtime: NessaRuntime(agent: "nessa"))
      summaries.append(
        NessaConversation(
          conversationId: id, title: title,
          preview: previewText,
          updatedAtMs: Date().timeIntervalSince1970 * 1000 - Double(index) * 3_600_000,
          running: false,
          // Every third chat in each made channel; the rest in none.
          channelId: index % 3 == 0 ? nil : Self.fixtureChannels[index % 3 - 1].channelId))
    }
    if richDecisions {
      for (index, chat) in SampleWorkChats.all(channel: Self.fixtureChannels[0].channelId).enumerated() {
        threads[chat.summary.id] = chat.view
        summaries.insert(chat.summary, at: index)
      }
    }
    self.summaries = summaries
    self.threads = threads
  }
  public func connect(address: String, credential: String, instance: String) {
    // A new connection ends what the last one announced.
    endReviews()
    generation += 1
    connected = true
  }
  private func endReviews() {
    let listeners = reviewListeners.values
    reviewListeners.removeAll()
    for listener in listeners { listener.finish() }
  }
  public func disconnect() {
    endReviews()
    let continuations = feeds.values.map { $0.1 }
    feeds.removeAll()
    for continuation in continuations {
      continuation.finish(throwing: NessaGatewayError.disconnected)
    }
    generation += 1
    connected = false
  }
  public func agents() throws -> [AgentProfile] {
    try requireConnection()
    return profiles
  }
  public func channels() throws -> [NessaChannel] {
    try requireConnection()
    return Self.fixtureChannels
  }
  public func list() throws -> NessaConversationList {
    try requireConnection()
    return NessaConversationList(
      conversations: summaries.filter { !archived.contains($0.id) }, complete: true)
  }
  public func listArchived() throws -> NessaConversationList {
    try requireConnection()
    return NessaConversationList(
      conversations: summaries.filter { archived.contains($0.id) }, complete: true)
  }
  public func setArchived(_ archive: Bool, conversationID: String) throws {
    _ = try read(conversationID)
    if archive { archived.insert(conversationID) } else { archived.remove(conversationID) }
    changed(conversationID)
  }
  public func read(_ id: String) throws -> NessaConversationView {
    try requireConnection()
    guard var view = threads[id] else {
      throw NessaGatewayError.conversationNotFound
    }
    if view.run == nil, let agent = profiles.first(where: { $0.id == view.runtime?.agent }) {
      let id = view.runtime?.model ?? agent.defaultModel
      view.run = agent.models.first { $0.id == id }.map {
        ChatRun(agent: agent.id, model: $0.id, freedom: .ask, freedoms: $0.freedoms)
      }
    }
    return view
  }
  public func create(agent: String?, model: String? = nil) throws -> String {
    try create(agent: agent, model: model, channel: nil)
  }
  public func create(agent: String?, model: String?, channel: String?) throws -> String {
    try create(
      conversationID: UUID().uuidString.lowercased(), agent: agent, model: model, channel: channel)
  }
  public func create(conversationID id: String, agent: String?, model: String?, channel: String?)
    throws -> String
  {
    try requireConnection()
    threads[id] = NessaConversationView(
      conversationId: id, messages: [], permissions: [], truncated: false,
      interactionViewError: nil, runtime: NessaRuntime(agent: agent ?? "nessa", model: model))
    summaries.insert(
      NessaConversation(
        conversationId: id, title: "Nessa", preview: "New conversation",
        updatedAtMs: Date().timeIntervalSince1970 * 1000, running: false, channelId: channel),
      at: 0)
    changed(id)
    return id
  }
  /// A development message with `#slow` takes a few seconds to land, one with `#fail` is
  /// turned away, and one with `#lost` gets no answer, so a slow, refused or unconfirmed send
  /// can be seen without a real Mac.
  @discardableResult
  public func send(_ text: String, attachments: [DraftAttachment], conversationID: String)
    async throws -> String
  {
    try await send(
      text, attachments: attachments, conversationID: conversationID,
      executionID: UUID().uuidString)
  }
  /// Sent as the turn the phone chose, as a Mac does, so the phone's sent bubble becomes the
  /// turn without being drawn a second time.
  @discardableResult
  public func send(
    _ text: String, attachments: [DraftAttachment], conversationID: String, executionID: String
  ) async throws -> String {
    if text.contains("#slow") { try await Task.sleep(for: .seconds(3)) }
    if text.contains("#fail") {
      throw NessaGatewayError.rejected("Your Mac didn’t take this message.")
    }
    if text.contains("#lost") { throw NessaGatewayError.timeout }
    let current = try read(conversationID)
    var turn = NessaTurn(
      executionId: executionID,
      userText: text + (attachments.filter { !$0.isImage }.map { "\n📎 " + $0.name }.joined()),
      status: "running", error: nil, parts: [])
    for attachment in attachments where attachment.isImage {
      images["mock:\(attachment.id)"] = attachment.data
    }
    turn.files = attachments.filter { !$0.isImage }.map {
      NessaFileAttachment(name: $0.name, mimeType: $0.mimeType, data: $0.data)
    }
    turn.attachments = attachments.filter(\.isImage).map {
      NessaStoredAttachment(digest: "mock:\($0.id)", mimeType: $0.mimeType, size: $0.data.count)
    }
    var next = current
    next.messages.append(turn)
    threads[conversationID] = next
    let title = summaries.first { $0.id == conversationID }?.title
    let channel = summaries.first { $0.id == conversationID }?.channelId
    summaries.removeAll { $0.id == conversationID }
    summaries.insert(
      NessaConversation(
        conversationId: conversationID, title: title,
        preview: text.isEmpty ? "Photo" : text,
        updatedAtMs: Date().timeIntervalSince1970 * 1000, running: true, channelId: channel),
      at: 0)
    changed(conversationID)
    let expectedGeneration = generation
    Task {
      try? await Task.sleep(for: .seconds(1.2))
      guard !Task.isCancelled, generation == expectedGeneration, connected,
        let thread = threads[conversationID]
      else { return }
      let messages = thread.messages.map { message -> NessaTurn in
        guard message.id == executionID else { return message }
        var completed = NessaTurn(
          executionId: message.id, userText: message.userText,
          status: "completed", error: nil,
          parts: [
            NessaPart(
              offset: 0, kind: "text",
              text: "I’m here. Tell me a little more about that.", messageId: "reply:" + message.id)
          ])
        completed.attachments = message.attachments
        completed.files = message.files
        return completed
      }
      var next = thread
      next.messages = messages
      threads[conversationID] = next
      summaries = summaries.map { summary in
        guard summary.id == conversationID else { return summary }
        return NessaConversation(
          conversationId: summary.id, title: summary.title,
          preview: "I’m here. Tell me a little more about that.", updatedAtMs: summary.updatedAtMs,
          running: messages.contains { $0.status == "running" }, channelId: summary.channelId)
      }
      changed(conversationID)
    }
    return executionID
  }
  public func delete(_ conversationID: String) throws {
    _ = try read(conversationID)
    threads.removeValue(forKey: conversationID)
    summaries.removeAll { $0.id == conversationID }
    changed(conversationID)
  }
  public func answer(
    _ permission: NessaPermission, option: NessaPermission.Option, conversationID: String
  ) throws {
    var view = try read(conversationID)
    guard view.permissions.contains(where: { $0.id == permission.id }) else {
      throw NessaGatewayError.rejected("No permission is pending in this mock conversation.")
    }
    view.permissions.removeAll { $0.id == permission.id }
    view.reviews.removeAll { $0.review == permission.review }
    threads[conversationID] = view
    changed(conversationID)
  }
  public func question(_ question: String, conversationID: String) throws -> NessaQuestion {
    guard let asked = try read(conversationID).asked.first(where: { $0.question == question })
    else { throw NessaGatewayError.rejected("Nothing is asked in this mock conversation.") }
    return asked
  }
  public func answer(
    _ question: NessaQuestion, choices: [NessaQuestionChoice], conversationID: String
  ) throws {
    var view = try read(conversationID)
    guard view.asked.contains(question) else {
      throw NessaGatewayError.rejected("Nothing is asked in this mock conversation.")
    }
    view.asked.removeAll { $0 == question }
    view.questions.removeAll { $0.question == question.question }
    threads[conversationID] = view
    changed(conversationID)
  }
  public func answer(_ ask: OwnerAsk, label: String, conversationID: String) async throws {
    guard let index = summaries.firstIndex(where: { $0.id == conversationID }),
      summaries[index].ask?.askId == ask.askId
    else { throw NessaGatewayError.rejected("Nothing is asked in this mock conversation.") }
    summaries[index].ask = nil
    _ = try await send(
      label, attachments: [], conversationID: conversationID,
      executionID: UUID().uuidString.lowercased())
  }
  public func give(_ freedom: AgentFreedom, conversationID: String) throws {
    var view = try read(conversationID)
    view.run?.freedom = freedom
    threads[conversationID] = view
    changed(conversationID)
  }
  /// The one review the development fixture waits on, so the Agents view's card can be seen
  /// and answered.
  static func fixturePermission(_ id: String) -> NessaPermission {
    NessaPermission(
      review: String(repeating: "7", count: 32),
      executionId: "\(id)-7", permissionId: "fixture", title: "Nessa wants to run a command",
      toolName: "shell", argumentsJson: "pnpm test:scale -- --only gateway",
      options: [
        NessaPermission.Option(id: "allow_once", label: "Allow once", effect: "allow"),
        NessaPermission.Option(id: "reject", label: "Deny", effect: "deny"),
      ])
  }
  private func requireConnection() throws { if !connected { throw NessaGatewayError.disconnected } }
}
