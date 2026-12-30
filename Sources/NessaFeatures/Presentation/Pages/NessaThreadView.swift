import NessaDesignSystem
import SwiftUI

struct NessaThreadView: View {
  var store: MessagesViewModel
  /// What this phone sent that the transcript doesn't show yet, drawn in line with it.
  var outgoing: OutgoingMessagesViewModel
  let conversationID: String
  let gatewayEntry: GatewayEntryKey?
  @State private var dictation: DictationViewModel
  let autoFocusComposer: Bool
  let titleOverride: String?
  /// The message a link to this chat asks for, and what is told once it was looked for.
  let sought: SoughtMessage?
  let onSought: (SoughtMessage) -> Void
  /// Opens what the chat's steps name: its changed files and the places beside it.
  let work: WorkContext?
  init(
    store: MessagesViewModel, outgoing: OutgoingMessagesViewModel, conversationID: String,
    gatewayEntry: GatewayEntryKey? = nil,
    dictation: DictationViewModel, autoFocusComposer: Bool = false, fadesIn: Bool = false,
    titleOverride: String? = nil,
    sought: SoughtMessage? = nil, onSought: @escaping (SoughtMessage) -> Void = { _ in },
    work: WorkContext? = nil
  ) {
    self.store = store
    self.outgoing = outgoing
    self.conversationID = conversationID
    self.gatewayEntry = gatewayEntry
    self.autoFocusComposer = autoFocusComposer
    // A chat that took Home's place without a slide fades its messages in under the composer
    // instead of showing them in one frame.
    _revealed = State(initialValue: !fadesIn)
    self.titleOverride = titleOverride
    self.sought = sought
    self.onSought = onSought
    self.work = work
    _dictation = State(initialValue: dictation)
  }
  @State private var messageContext = MessageContextController()
  /// The chat's one file loader: its file bubbles open one file at a time, in the text viewer or Quick Look.
  @State private var files = FilePreviewLoader()
  @State private var position = ScrollPosition(edge: .bottom)
  @State private var composer = ComposerDraftViewModel()
  @State private var details = false
  @State private var opened: OpenedSteps?
  /// The files the chat's work changed, as last read.
  @State private var changes: ChangeList?
  @State private var activeDecision: NessaPermission?
  @State private var hasLoadedHistory = false
  /// How many rows at the start still wait to be drawn; nil until the chat has any.
  @State private var undrawn: Int?
  /// Those rows are joining, above what is on screen.
  @State private var filling = false
  /// Until the reader scrolls away from the newest message, the thread stays pinned there
  /// as late layout (photos, the composer's height, streamed text) grows the content.
  @State private var readerScrolled = false
  /// Whether the newest message is out of reach, so a nudge at the bottom shows no arrow.
  @State private var awayFromLatest = false
  /// The messages have faded in, for a chat that opened in Home's place (see `fadesIn`).
  @State private var revealed: Bool
  /// How the look for a sought message goes; nil when none does, or the reader moved on.
  @State private var seeking: Seeking?
  /// The message last found, in place and marked.
  @State private var found: ChatAddress.Turn?
  @State private var layoutClock = LayoutSettleClock()
  private static let bottomMarker = "thread-bottom"
  nonisolated private static func scrollRange(_ geometry: ScrollGeometry) -> CGFloat {
    ThreadScrollMetrics.bottomOffset(
      contentHeight: geometry.contentSize.height, containerHeight: geometry.containerSize.height,
      topInset: geometry.contentInsets.top)
  }
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.nessaScreenPlacement) private var column
  @Environment(\.chatNames) private var chatNames
  @Environment(\.openURL) private var openURL
  /// What the reader sees: the gateway's view, the turns read before it, and each message the
  /// gateway sent again as one.
  private var current: NessaConversationView? {
    store.shownView(conversationID)
  }
  private var name: String { store.agentName(for: conversationID) }

  /// The turn the agent is working on, which the composer's Stop button stops.
  private var runningTurn: String? {
    current?.messages.last { $0.status == "running" }.map {
      store.currentExecution($0.id, in: conversationID)
    }
  }
  private var working: Bool { runningTurn != nil }
  private func stop(_ turn: String) {
    Task { await store.stopTurn(turn, in: conversationID) }
  }
  /// The transcript's turns, then what this phone sent that they don't show yet.
  private var rows: [ThreadRow] {
    let turns = current?.messages ?? []
    // A row shows every try folded into it, and what joined it, so a message sent as any of
    // them is shown there.
    let shown = Set(turns.flatMap { $0.executions + $0.joined.map(\.id) })
    let replies = store.replyProjection(in: conversationID)
    // A chat that shows only what its agent posts has turns with nothing to show. An empty
    // row would still take its gap.
    return turns.filter { shows($0, replies) }.map { turn in
      ThreadRow.turn(
        turn, adopted: turn.executions.lazy.compactMap { outgoing.sent(as: $0) }.first)
    }
      + outgoing.messages(in: conversationID, entry: gatewayEntry, shown: shown)
      .map(ThreadRow.outgoing)
  }
  private func undrawnRows(of rows: [ThreadRow]) -> Int {
    min(undrawn ?? OpeningTurns.undrawn(lines: rows.map(\.leastLines)), rows.count)
  }
  /// Draws the rows that wait, a few at a time so none holds up a touch, once the chat is open
  /// and nothing moves it.
  private func drawOlder() async {
    guard current != nil else { return }
    if undrawn == nil {
      undrawn = undrawnRows(of: rows)
      filling = undrawn != 0
    }
    guard filling else { return }
    try? await Task.sleep(for: .seconds(MessagesStyle.openFillDelay))
    while let left = undrawn, left > 0, !Task.isCancelled {
      if !layoutClock.readerDriving, Date() >= layoutClock.followUntil {
        layoutClock.prepended = true
        undrawn = max(0, left - OpeningTurns.step)
      }
      try? await Task.sleep(for: .seconds(MessagesStyle.openFillPause))
    }
    // Left halfway, it goes on when the chat is back on screen.
    guard !Task.isCancelled else { return }
    filling = false
    if layoutClock.offset < MessagesStyle.earlierReach { readEarlier() }
  }
  private enum Seeking { case started, slow, missing }
  /// Brings the message a link asked for into view. Among messages not read yet, they are read
  /// until it is there; the chat stays at its newest where it can't be found.
  private func seek() async {
    guard let sought else { return }
    defer { onSought(sought) }
    let began = Date()
    seeking = .started
    // The thread stops following its newest message meanwhile.
    readerScrolled = true
    while !Task.isCancelled, let now = seeking {
      let waited = Date().timeIntervalSince(began)
      if let current {
        if current.messages.contains(where: { $0.holds(sought.turn.id) }) {
          await show(sought.turn)
          return
        }
        if !current.earlier || store.earlierFailed(conversationID) || !store.connected {
          // What is held may be older than the message: the chat is being read again.
          if waited > MessagesStyle.seekFresh { break }
        } else {
          drawAll()
          if !store.loadingEarlier(conversationID) { store.loadEarlier(conversationID) }
        }
      }
      if waited > MessagesStyle.seekLimit { break }
      if now == .started, waited > MessagesStyle.seekQuiet { seeking = .slow }
      try? await Task.sleep(for: .seconds(MessagesStyle.seekPause))
    }
    guard !Task.isCancelled, seeking != nil else { return }
    seeking = .missing
    readerScrolled = false
    follow(animated: false)
    try? await Task.sleep(for: .seconds(MessagesStyle.seekNotice))
    seeking = nil
  }
  private func show(_ turn: ChatAddress.Turn) async {
    found = turn
    drawAll()
    // Laid out first: a scroll to a row not drawn yet goes nowhere.
    try? await Task.sleep(for: .seconds(MessagesStyle.seekPause * 2))
    guard !Task.isCancelled, seeking != nil else { return }
    seeking = nil
    let opening = Date() < layoutClock.openedAt.addingTimeInterval(MessagesStyle.openSettleTime)
    layoutClock.followUntil = Date().addingTimeInterval(MessagesStyle.followSettleTime)
    withAnimation(opening || reduceMotion ? nil : MessagesStyle.jumpToLatestAnimation) {
      position.scrollTo(id: SoughtMark.id, anchor: .top)
    }
  }
  private func drawAll() {
    guard undrawn != 0 else { return }
    if undrawnRows(of: rows) != 0 { layoutClock.prepended = true }
    undrawn = 0
  }
  private func shows(_ turn: NessaTurn, _ replies: ConversationReplies) -> Bool {
    turn.showsSomething(
      messages: replies.messages(in: turn.id).count,
      retrying: store.retryCaption(turn.id, in: conversationID) != nil)
  }
  // Content edits keep their identity, so streamed text doesn't replay the entrance.
  private var messageStructure: [String] {
    let replies = store.replyProjection(in: conversationID)
    let answering = current?.answering
    var names: [String] = []
    for row in rows {
      names.append(row.id)
      guard case .turn(let turn, _) = row else { continue }
      names += replies.messages(in: turn.id).filter(\.outgoing).map(\.id)
      names += ChatTurnView<EmptyView>.shape(turn, answering: turn.id == answering)
    }
    names += reviews.map(\.id)
    names += current?.asked.map(\.id) ?? []
    if ownChanges != nil { names.append("changes") }
    if shownPlan != nil { names.append("plan") }
    return names
  }
  /// The plan of the turn the chat ends with, or of one still being worked on.
  private var shownPlan: NessaPlan? {
    guard let view = current, let plan = view.plan, !plan.steps.isEmpty,
      plan.running || view.messages.last?.executions.contains(plan.executionId) == true
    else { return nil }
    return plan
  }
  private var shownChanges: ChangeList? {
    guard let changes, changes.state == .ready, changes.count > 0 else { return nil }
    return changes
  }
  /// A project's own chat speaks for every chat in it, whose changes are too many to tell
  /// anything there.
  private var ownChanges: ChangeList? { ofProject ? nil : shownChanges }
  private var ofProject: Bool { titleOverride != nil || store.isCoordinator(conversationID) }
  /// What waits for leave or a decision. The agent's own ask holds up no turn of it.
  private var reviews: [NessaPermission] {
    (current?.permissions ?? []) + [store.ask(in: conversationID)].compactMap(\.self)
  }
  /// The agent stands still until the person answers.
  private var waiting: Bool {
    current?.permissions.isEmpty == false || current?.asked.isEmpty == false
  }
  /// A push asks about the changed files itself, so they stand on its card alone.
  private var pushing: Bool { current?.permissions.contains { $0.push != nil } == true }
  /// What reading the changed files again depends on: a call that may have changed one ended,
  /// or the turn did.
  private var changesKey: ChangesKey {
    let turns = current?.messages ?? []
    let ended = turns.reduce(0) { sum, turn in
      sum + (turn.tools ?? []).count { $0.endedAtMs != nil && ChatStep.mayChangeFiles($0) }
    }
    return ChangesKey(
      ended: ended, turn: turns.last?.id, working: working, revision: store.connectionRevision)
  }
  private struct ChangesKey: Hashable {
    let ended: Int
    let turn: String?
    let working: Bool
    let revision: Int
  }
  private func readChanges() async {
    guard !unmade, let port = work?.work.changes else { return }
    // Several calls often end together: read once they have.
    if changes != nil {
      try? await Task.sleep(for: .seconds(1))
      guard !Task.isCancelled else { return }
    }
    // One that can't be read leaves what was shown.
    if let read = try? await port.changes(in: conversationID), !Task.isCancelled { changes = read }
  }
  private func openChanges() { work?.open(.changes(chat: conversationID)) }
  private var headerDetail: String? {
    // A project's own chat is titled with the project's name already.
    let project = titleOverride == nil ? store.projectName(of: conversationID) : nil
    let parts = [project, ofProject ? nil : changes?.branch].compactMap { $0 }.filter { !$0.isEmpty }
    return parts.isEmpty ? nil : parts.joined(separator: ", ")
  }
  private var headerActions: [NessaAction] {
    if composer.reply != nil {
      return [NessaAction("Close replies", icon: .close) { composer.reply = nil }]
    }
    return [NessaAction("Chat details", icon: .details, chosen: details) { details.toggle() }]
  }
  private var overlayOpen: Bool { composer.reply != nil || messageContext.selection != nil }
  private var replyBubbleCount: Int {
    (current?.messages ?? []).reduce(0) { $0 + $1.displayBubbles.count }
  }
  var body: some View {
    let replies = store.replyProjection(in: conversationID)
    let threadGround = transcript(replies: replies)
    .messagesAmbientGround()
    .environment(\.messageContext, messageContext)
    .blur(
      radius: composer.reply != nil
        ? MessagesStyle.replyBackgroundBlur
        : (messageContext.selection == nil ? 0 : MessagesStyle.contextBackgroundBlur)
    )
    .accessibilityHidden(messageContext.selection != nil || composer.reply != nil)
    let threadOverlays = threadGround
    .overlay {
      if composer.reply != nil {
        ReplyThreadView(
          replies: replies, conversationID: conversationID, agentName: name,
          store: store, selection: $composer.reply, draft: $composer.text,
          attachments: $composer.attachments,
          dictation: dictation,
          onSend: send
        )
        .blur(radius: messageContext.selection == nil ? 0 : MessagesStyle.contextBackgroundBlur)
        .accessibilityHidden(messageContext.selection != nil)
        .transition(.opacity)
      }
    }
    .overlay {
      // Read where the navigation bar ends before the overlay spreads over the whole screen.
      GeometryReader { bar in
        MessageContextOverlay(controller: messageContext, topClearance: bar.safeAreaInsets.top)
          .ignoresSafeArea()
      }
    }
    // Closing a message's menu fades the menu and the blur behind it out together, instead of
    // both vanishing in one frame; opening keeps the menu's own spring.
    let threadFeedback = threadOverlays
    .animation(
      .easeOut(duration: MessagesStyle.contextFadeDuration), value: messageContext.selection?.id)
    .animation(
      reduceMotion ? nil : MessagesStyle.messageFollowAnimation, value: composer.reply != nil
    )
    .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.5), trigger: replyBubbleCount) {
      old, new in
      hasLoadedHistory && old > 0 && new > old
    }
    // A hold that opens a message's menu taps once as it opens, as the inbox's system menus do.
    .sensoryFeedback(.impact(weight: .light), trigger: messageContext.selection?.id) { old, new in
      old == nil && new != nil
    }
    // The system's own navigation bar, so its back button and edge swipe are the real ones.
    // While a reply thread or a message's menu covers the screen, the bar's controls step
    // aside rather than the bar itself, so the layout under it never moves.
    threadFeedback
    .navigationBarBackButtonHidden(overlayOpen)
    .nessaPanel(item: $opened) { opened in
      switch opened {
      case .run(let turn, let run):
        if let run = steps(run, in: turn) { StepsSheet(run: run) }
      case .plan:
        if let plan = current?.plan { PlanSheet(plan: plan) }
      }
    }
    .nessaPanel(isPresented: $details) {
      ChatDetailsSheet(
        title: titleOverride ?? store.chatName(conversationID), chat: conversationID,
        store: store, work: work, branch: ofProject ? nil : changes?.branch,
        changes: ownChanges, ofProject: ofProject)
    }
    .modifier(
      ChatHeader(
        title: ThreadTitle(
          title: titleOverride ?? store.chatName(conversationID), detail: headerDetail,
          agent: current?.runtime?.agent ?? current?.run?.agent
            ?? store.agentID(for: conversationID),
          onDetails: { details = true }),
        actions: headerActions, hidden: messageContext.selection != nil))
    .task(id: changesKey) { await readChanges() }
    .task(id: current != nil) { await drawOlder() }
    .task(id: sought) { await seek() }
    .environment(\.filePreviews, files)
    .filePreview(files)
    .navigationDestination(item: $activeDecision) { permission in
      DecisionDetailView(
        permission: permission,
        source: store.decisionSource(for: conversationID),
        background: store.decisionBackground(for: conversationID),
        onAnswer: { option in
          let answer = await store.answer(permission, option: option, in: conversationID)
          if answer == .taken { activeDecision = nil }
          return answer
        }
      )
      .nessaChevronBackButton()
      // A page opened over this one is told anew what its words lead to.
      .environment(\.chatNames, chatNames)
      .environment(\.openURL, openURL)
      // In an opened Duo's column no bar holds the way back.
      .environment(
        \.nessaColumnChrome,
        NessaColumnChrome(
          leading: column == .detail
            ? [NessaAction("Back", icon: .chevronLeft) { activeDecision = nil }] : []))
    }
    // The details sheet and a decision opened from the chat cover the composer: its keyboard
    // goes down first rather than staying over them or rising again on return.
    .nessaDismissesKeyboard(onChangeOf: details)
    .nessaDismissesKeyboard(onChangeOf: activeDecision?.id)
    .onAppear {
      composer.live(on: store.drafts, as: conversationID)
      outgoing.onScreen(conversationID, entry: gatewayEntry, true)
    }
    .onDisappear { outgoing.onScreen(conversationID, entry: gatewayEntry, false) }
    // A chat the gateway hasn't made yet has nothing to watch; watching starts once it has.
    .task(id: WatchKey(revision: store.connectionRevision, made: !unmade)) {
      guard !unmade else { return }
      await store.watchConversation(conversationID)
    }
  }

  private var unmade: Bool { outgoing.isUnmade(conversationID, entry: gatewayEntry) }
  private func readEarlier() {
    guard current?.earlier == true, !filling, undrawnRows(of: rows) == 0,
      !store.loadingEarlier(conversationID),
      !store.earlierFailed(conversationID)
    else { return }
    store.loadEarlier(conversationID)
  }
  private var firstPoint: NessaConversationPoint? {
    current?.messages.first.map(NessaConversationPoint.init(startOf:))
  }
  /// Notes that a page arrived above, so the height it adds isn't taken for a new message. The
  /// scroll range can change before `onChange` runs, so whichever comes first asks.
  private func noteEarlierPage() {
    let new = firstPoint
    defer { layoutClock.firstPoint = new }
    let turns = current?.messages ?? []
    guard let old = layoutClock.firstPoint, let new,
      ThreadStart.prepended(old: old, new: new, in: turns)
    else { return }
    let replies = store.replyProjection(in: conversationID)
    if ThreadStart.drewBefore(old, in: turns, shows: { shows($0, replies) }) {
      layoutClock.prepended = true
    } else {
      // It added no height, so nothing scrolls to ask for the page before it.
      readEarlier()
    }
  }
  private struct WatchKey: Equatable {
    let revision: Int
    let made: Bool
  }

  @ViewBuilder
  private func transcript(replies: ConversationReplies) -> some View {
    let shownRows = rows
    // The oldest turn leaves as a new one arrives, and the scroll is put right at once: rows
    // still easing from where they stood would be drawn too low meanwhile.
    let sameTop = layoutClock.firstRow == nil || layoutClock.firstRow == shownRows.first?.id
    let animateMessages = hasLoadedHistory && !reduceMotion && sameTop
    Group {
      ScrollView {
        // Eager, not lazy: a lazy stack guesses the height of rows off screen, so a scroll to
        // the newest message landed in one frame and came to rest a few points off. The
        // gateway sends at most the 24 most recent turns, and `undrawn` spreads them over the
        // first moments.
        VStack(spacing: StepsStyle.gap) {
          let undrawn = undrawnRows(of: shownRows)
          let answering = current?.answering
          if undrawn == 0, let current {
            EarlierMessagesRow(
              earlier: current.earlier, missing: current.truncated, connected: store.connected,
              loading: store.loadingEarlier(conversationID),
              failed: store.earlierFailed(conversationID)
            ) { store.loadEarlier(conversationID) }
          }
          ForEach(shownRows.dropFirst(undrawn)) { row in
            // A container, not a Group: a Group hands its transition to each branch, so the
            // transcript taking over a sent message (outgoing → turn, one row id) removed the
            // sent bubble and rose the turn's in a second time. The row rises once; the
            // handoff swaps its content in place, the bubble staying where it is.
            ZStack(alignment: .top) {
              switch row {
              case .turn(let turn, _):
                turnView(
                  turn, answering: turn.id == answering,
                  last: turn.id == (answering ?? current?.messages.last?.id), replies: replies
                )
                  .transition(.identity)
              case .outgoing(let message):
                OutgoingMessageView(message: message) {
                  outgoing.retry(message.id, store: store)
                }
                .transition(.identity)
              }
            }
            // A new turn arrives as the reader's own sent bubble, so the whole turn rises
            // out of the composer; replies inside it then grow in on their own. One leaves
            // when its message joins the turn above, which shows it from then on.
            .transition(
              .asymmetric(
                insertion: MessagesStyle.bubbleInsertion(outgoing: true), removal: .identity))
          }
          asks
          if let error = current?.interactionViewError {
            Text(error).font(MessagesStyle.caption).foregroundStyle(MessagesStyle.secondary)
          }
        }
        .animation(
          animateMessages ? MessagesStyle.bubbleEntranceAnimation : nil,
          value: messageStructure
        )
        // An empty chat scrolls over the whole width too.
        .frame(maxWidth: .infinity)
        .padding(.horizontal, NessaSpacing.md).padding(.vertical, NessaSpacing.sm)
        // History can arrive a beat after the thread opens, and a chat that took Home's place
        // shows its messages a beat after it; fade them in rather than pop.
        .animation(reduceMotion ? nil : NessaMotion.standard()) {
          $0.opacity(!revealed || (current == nil && rows.isEmpty) ? 0 : 1)
        }
        // The thread's last point, as a view the scroll position can move to. On device a
        // follow to the bottom edge stepped in single frames where a follow to a view eases.
        .overlay(alignment: .bottom) {
          Color.clear.frame(height: 0).id(Self.bottomMarker).accessibilityHidden(true)
        }
      }.scrollPosition($position, anchor: .bottom)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        // The keyboard goes as soon as the reader drags the thread or taps it. Interactive
        // dismissal waited for a drag to reach the keyboard itself, which the composer between
        // them kept a drag in the thread from ever doing.
        .messagesChatScrollEdges().nessaDragDismissesKeyboard()
        .nessaTapDismissesKeyboard()
        // The pin has one owner, `readerScrolled`, and only the reader moves it. The thread's
        // own follow scrolls never do, even when content keeps growing under them and they
        // come to rest short of the bottom.
        .onScrollPhaseChange { _, phase, context in
          switch phase {
          case .interacting:
            readerScrolled = true
            layoutClock.readerDriving = true
            seeking = nil
          case .idle:
            let gap = Self.scrollRange(context.geometry) - context.geometry.contentOffset.y
            let away = gap > MessagesStyle.followDistance
            let reader = layoutClock.readerDriving
            let ours = Date() < layoutClock.followUntil
            layoutClock.readerDriving = false
            // A drag settles by where it stopped, and so does a scroll the reader asked the
            // system for (a status-bar tap, VoiceOver) once layout is quiet. The system's own
            // scroll after a layout change (the keyboard rising) is not the reader's.
            if reader || (!ours && Date() >= layoutClock.settlesAt) {
              readerScrolled = away
            } else if !readerScrolled && gap > MessagesStyle.pinTolerance && composer.reply == nil {
              // Short by any amount: a follow that rests even a few points up leaves the
              // newest line under the composer.
              follow(animated: followAnimates)
            }
          default:
            break
          }
        }
        .onScrollGeometryChange(for: Bool.self) { geometry in
          Self.scrollRange(geometry) - geometry.contentOffset.y > MessagesStyle.followDistance
        } action: { _, away in
          awayFromLatest = away
        }
        .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentInsets.top }) { _, inset in
          layoutClock.topInset = inset
        }
        .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, offset in
          layoutClock.offset = offset
          // Coming near the top reads the messages before it.
          if readerScrolled && offset < MessagesStyle.earlierReach { readEarlier() }
        }
        .onChange(of: shownRows.first?.id, initial: true) { _, first in
          layoutClock.firstRow = first
        }
        .onScrollGeometryChange(for: ScrollSpan.self) { geometry in
          ScrollSpan(range: Self.scrollRange(geometry), container: geometry.containerSize.height)
        } action: { was, now in
          let (old, new) = (was.range, now.range)
          noteEarlierPage()
          // Messages before the top arrived above the reader: what they were reading
          // stays where it was.
          if layoutClock.prepended {
            layoutClock.prepended = false
            if new > old {
              if readerScrolled {
                position.scrollTo(y: layoutClock.offset + layoutClock.topInset + new - old)
              } else if composer.reply == nil {
                follow(animated: false)
              }
              return
            }
          }
          // A chat that fits on screen has no top to scroll to: read on.
          if new < MessagesStyle.earlierReach { readEarlier() }
          // Content or container grew under the reader: keep the newest message in place.
          // Shrinking never hides the newest message, so it needs nothing.
          guard new > old else { return }
          layoutClock.settlesAt = Date().addingTimeInterval(MessagesStyle.layoutSettleWindow)
          guard !readerScrolled && composer.reply == nil else { return }
          if was.container == now.container {
            follow(animated: followAnimates)
          } else {
            // The keyboard resizes the list before it insets it, and a scroll asked for in
            // between stops where the list ended before.
            Task {
              guard !readerScrolled else { return }
              follow(animated: followAnimates)
            }
          }
        }
        .onChange(of: current != nil, initial: true) { _, loaded in
          hasLoadedHistory = loaded
        }
        // For a page that added no height, which the scroll range never tells of.
        .onChange(of: firstPoint, initial: true) { _, _ in noteEarlierPage() }
        .onAppear {
          layoutClock.openedAt = Date()
          // Its own transaction, apart from the one that opened the chat with animations off.
          if !revealed {
            withAnimation(reduceMotion ? nil : NessaMotion.standard()) { revealed = true }
          }
        }
        // On the list, inside the safe area the bar below leaves, so it rests just above the
        // composer without ever changing the bar's height (which would grow the scroll range
        // and set the thread following itself). It shows only when the reader has left the
        // newest message, the pin's own state.
        .messagesFooterGround()
        .overlay(alignment: .top) {
          ZStack {
            if let seeking, seeking != .started {
              MessagesStatusPill(
                seeking == .slow
                  ? "Looking for the message…" : "That message isn’t in this chat anymore",
                working: seeking == .slow
              )
              .transition(.opacity)
            }
          }
          .animation(reduceMotion ? nil : NessaMotion.standard(), value: seeking)
          .padding(.top, NessaSpacing.xs)
        }
        .overlay(alignment: .bottomTrailing) {
          ZStack {
            if readerScrolled && awayFromLatest {
              MessagesJumpToLatest {
                readerScrolled = false
                follow(animated: !reduceMotion, animation: MessagesStyle.jumpToLatestAnimation)
              }
              .transition(
                .scale(scale: MessagesStyle.swapScale, anchor: .trailing)
                  .combined(with: .opacity))
            }
          }
          .animation(
            reduceMotion ? nil : NessaMotion.morph, value: readerScrolled && awayFromLatest)
          .padding(.trailing, MessagesStyle.horizontal)
          .padding(.bottom, NessaSpacing.xs)
        }
        .messagesBar(edge: .bottom) {
          if composer.reply == nil {
            VStack(spacing: NessaSpacing.xs) {
              ConnectionStatusBanner(store: store)
              if store.pendingLoadError != nil { PendingDeliveryUnavailable(store: store) }
              ForEach(store.phoneDeliveries(in: conversationID)) { delivery in
                PhoneDeliveryRow(delivery: delivery, store: store)
              }
              ForEach(store.pendingSubmissions(in: conversationID), id: \.requestID) { command in
                PendingCommandActions(command: command, store: store)
              }
              MessageComposer(
                draft: $composer.text, reply: $composer.reply, attachments: $composer.attachments,
                recipient: name,
                dictation: dictation,
                sending: store.sending
                  || outgoing.isSending(in: conversationID, entry: gatewayEntry),
                connected: store.connected,
                attachmentPolicy: store.attachmentPolicy,
                submissionAllowed: store.canSubmit(in: conversationID) && !unmade,
                submissionUnavailableReason: store.submissionUnavailableReason(in: conversationID),
                autoFocus: autoFocusComposer, working: working,
                onStop: runningTurn.map { turn in { stop(turn) } },
                stopAvailable: store.connected && !store.accessRevoked, onSend: send)
            }
          }
        }
    }
  }

  /// The message leaves the composer at once and shows in the chat as sent; if it doesn't get
  /// through, it says so under itself, with a way to try again.
  private func send() {
    // Sending brings the reader back to the newest message; the new turn's growth follows.
    readerScrolled = false
    outgoing.send(
      composer.text, attachments: composer.attachments, reply: composer.reply,
      to: conversationID, entry: gatewayEntry, store: store)
    composer.text = ""
    composer.attachments = []
  }

  private func turnView(
    _ turn: NessaTurn, answering: Bool, last: Bool, replies: ConversationReplies
  ) -> some View {
    ChatTurnView(
      turn: turn, conversationID: conversationID, store: store, replies: replies,
      answering: answering, waiting: waiting, sought: found,
      reply: { composer.reply = $0 }, open: { opened = .run(turn: turn.id, run: $0.id) }
    ) {
      if last {
        if let plan = shownPlan {
          PlanRow(plan: plan) { opened = .plan }.transition(.opacity)
        }
        if let changes = ownChanges, work != nil, !pushing {
          ChangedFilesRow(changes: changes, open: openChanges)
            .transition(.opacity)
        }
      }
    }
  }

  /// Everything that waits on the person, answered in place.
  @ViewBuilder private var asks: some View {
    ForEach(reviews) { permission in
      ReviewCard(
        permission: permission,
        changes: work == nil ? nil : shownChanges, openChanges: openChanges,
        due: permission.deadline.flatMap { store.phoneTime($0.dueAtMs, in: conversationID) },
        onSay: say, onRead: { activeDecision = permission }
      ) { option in
        await store.answer(permission, option: option, in: conversationID)
      }
      .transition(MessagesStyle.bubbleInsertion(outgoing: false))
    }
    .disabled(!store.connected)
    ForEach(current?.asked ?? []) { question in
      QuestionCard(question: question) { choices in
        await store.answer(question, choices: choices, in: conversationID)
      }
      .transition(MessagesStyle.bubbleInsertion(outgoing: false))
    }
    .disabled(!store.connected)
  }

  /// The person's words on what they refused, as a message of theirs.
  private func say(_ words: String) {
    readerScrolled = false
    outgoing.send(
      words, attachments: [], reply: nil, to: conversationID, entry: gatewayEntry, store: store)
  }

  /// A run as it stands now, for the sheet that shows it while the agent goes on.
  private func steps(_ run: String, in turn: String) -> StepRun? {
    current?.messages.first { $0.id == turn }?.runs.first { $0.id == run }
  }

  /// While the thread is first settling (photos, the composer) the pin is invisible; after
  /// that, growth is a new message, so the list follows it on the message timing.
  private var followAnimates: Bool {
    !reduceMotion && hasLoadedHistory
      && Date() > layoutClock.openedAt.addingTimeInterval(MessagesStyle.openSettleTime)
  }

  private func follow(
    animated: Bool, animation: Animation = MessagesStyle.messageFollowAnimation
  ) {
    layoutClock.followUntil =
      animated ? Date().addingTimeInterval(MessagesStyle.followSettleTime) : .distantPast
    withAnimation(animated ? animation : nil) {
      position.scrollTo(id: Self.bottomMarker, anchor: .bottom)
    }
  }
}

/// What a chat's sheet of steps shows.
private enum OpenedSteps: Identifiable, Hashable {
  case run(turn: String, run: String)
  case plan
  var id: Self { self }
}

/// What the thread's scroll is doing, read when a scroll comes to rest. A reference, so
/// stamping it on every layout change doesn't re-render the thread.
private final class LayoutSettleClock {
  /// Scrolls that settle before this were started by layout, not by the reader.
  var settlesAt = Date.distantPast
  var openedAt = Date()
  /// The reader's finger has moved the list since it last came to rest.
  var readerDriving = false
  /// Where the thread is scrolled to, from the top.
  var offset: CGFloat = 0
  /// What the header covers of it, which a scroll to a point counts from.
  var topInset: CGFloat = 0
  /// The first row last drawn.
  var firstRow: String?
  /// Where the messages held began when last looked at.
  var firstPoint: NessaConversationPoint?
  /// Messages before the top were just put above; the next growth is theirs.
  var prepended = false
  /// Until then, a scroll that comes to rest is the thread's own animated follow. A deadline,
  /// not a flag, because a follow with nowhere to go reports no phases and would leave a flag
  /// set, turning the reader's next status-bar tap into "ours".
  var followUntil = Date.distantPast
}

/// How far the list scrolls, and the height it is seen through.
private struct ScrollSpan: Equatable {
  let range: CGFloat
  let container: CGFloat
}

/// One row of a chat: a turn of its transcript, or a message this phone sent that the
/// transcript doesn't show yet. A turn a sent message became keeps that message's identity.
private enum ThreadRow: Identifiable {
  case turn(NessaTurn, adopted: UUID?)
  case outgoing(OutgoingMessagesViewModel.Message)
  var id: String {
    switch self {
    case .turn(let turn, let adopted): adopted.map { "sent:" + $0.uuidString } ?? turn.id
    case .outgoing(let message): "sent:" + message.id.uuidString
    }
  }
  var leastLines: Int {
    if case .turn(let turn, _) = self { turn.leastLines } else { 1 }
  }
}
