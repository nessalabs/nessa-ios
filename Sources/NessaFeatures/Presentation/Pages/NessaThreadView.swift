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
  let projectThreads: (count: Int, waiting: Bool, action: () -> Void)?
  /// Opens what the chat's steps name: its changed files and the places beside it.
  let work: WorkContext?
  init(
    store: MessagesViewModel, outgoing: OutgoingMessagesViewModel, conversationID: String,
    gatewayEntry: GatewayEntryKey? = nil,
    dictation: DictationViewModel, autoFocusComposer: Bool = false, fadesIn: Bool = false,
    titleOverride: String? = nil,
    projectThreads: (count: Int, waiting: Bool, action: () -> Void)? = nil,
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
    self.projectThreads = projectThreads
    self.work = work
    _dictation = State(initialValue: dictation)
  }
  @State private var messageContext = MessageContextController()
  /// The chat's one file loader: its file bubbles open one file at a time, in the text viewer or Quick Look.
  @State private var files = FilePreviewLoader()
  @State private var position = ScrollPosition(edge: .bottom)
  @State private var composer = ComposerDraftViewModel()
  @State private var details = false
  @State private var activeDecision: NessaPermission?
  @State private var hasLoadedHistory = false
  /// Until the reader scrolls away from the newest message, the thread stays pinned there
  /// as late layout (photos, the composer's height, streamed text) grows the content.
  @State private var readerScrolled = false
  /// Whether the newest message is out of reach, so a nudge at the bottom shows no arrow.
  @State private var awayFromLatest = false
  /// The messages have faded in, for a chat that opened in Home's place (see `fadesIn`).
  @State private var revealed: Bool
  @State private var layoutClock = LayoutSettleClock()
  private static let bottomMarker = "thread-bottom"
  nonisolated private static func scrollRange(_ geometry: ScrollGeometry) -> CGFloat {
    ThreadScrollMetrics.bottomOffset(
      contentHeight: geometry.contentSize.height, containerHeight: geometry.containerSize.height,
      topInset: geometry.contentInsets.top)
  }
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
    // A row shows every try folded into it, so a message sent as any of them is shown there.
    let shown = Set(turns.flatMap(\.executions))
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
  private func shows(_ turn: NessaTurn, _ replies: ConversationReplies) -> Bool {
    turn.showsSomething(
      messages: replies.messages(in: turn.id).count,
      retrying: store.retryCaption(turn.id, in: conversationID) != nil)
  }
  // Content edits keep their identity, so streamed text doesn't replay the entrance.
  private var messageStructure: [String] {
    let replies = store.replyProjection(in: conversationID)
    return rows.flatMap { row in
      guard case .turn(let turn, _) = row else { return [row.id] }
      var ids = [row.id]
      ids += replies.messages(in: turn.id).map(\.id)
      if turn.awaitsReply { ids.append(turn.id + ":typing") }
      return ids
    }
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
    // Named for the back button's history menu; the principal title draws it in the bar.
    .navigationTitle(NessaScreenTitle.chat(titleOverride ?? name))
    .nessaInlineNavigationTitle()
    .navigationBarBackButtonHidden(overlayOpen)
    .toolbar {
      ToolbarItem(placement: .principal) {
        ThreadTitle(
          name: titleOverride ?? name, seed: conversationID, working: working,
          onDetails: { details = true })
          .opacity(messageContext.selection == nil ? 1 : 0)
          .disabled(messageContext.selection != nil)
      }
      if let projectThreads, composer.reply == nil, messageContext.selection == nil {
        ToolbarItem(placement: .automatic) {
          ProjectThreadsButton(
            count: projectThreads.count, waiting: projectThreads.waiting,
            action: projectThreads.action)
        }
      }
      if composer.reply != nil && messageContext.selection == nil {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close replies", systemImage: "xmark") { composer.reply = nil }
        }
      }
    }
    .sheet(isPresented: $details) {
      AgentDetailsView(
        name: name, conversationID: conversationID, store: store, starting: work?.work.starting)
    }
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
    guard current?.earlier == true, !store.loadingEarlier(conversationID),
      !store.earlierFailed(conversationID)
    else { return }
    store.loadEarlier(conversationID)
  }
  private struct WatchKey: Equatable {
    let revision: Int
    let made: Bool
  }

  @ViewBuilder
  private func transcript(replies: ConversationReplies) -> some View {
    let animateMessages = hasLoadedHistory && !reduceMotion
    Group {
      ScrollView {
        // Eager, not lazy: a lazy stack guesses the height of rows off screen, so a scroll to
        // the newest message landed in one frame and came to rest a few points off. The
        // gateway sends at most the 24 most recent turns, so laying them all out is cheap.
        VStack(spacing: MessagesStyle.groupSpacing) {
          let shownRows = rows
          if current?.messages.isEmpty == true && shownRows.isEmpty {
            Text("Message \(name) to get started.").font(MessagesStyle.caption).foregroundStyle(
              MessagesStyle.secondary)
          }
          if let current {
            EarlierMessagesRow(
              earlier: current.earlier, missing: current.truncated, connected: store.connected,
              loading: store.loadingEarlier(conversationID),
              failed: store.earlierFailed(conversationID)
            ) { store.loadEarlier(conversationID) }
          }
          ForEach(shownRows) { row in
            // A container, not a Group: a Group hands its transition to each branch, so the
            // transcript taking over a sent message (outgoing → turn, one row id) removed the
            // sent bubble and rose the turn's in a second time. The row rises once; the
            // handoff swaps its content in place, the bubble staying where it is.
            ZStack(alignment: .top) {
              switch row {
              case .turn(let turn, _): turnView(turn, replies: replies).transition(.identity)
              case .outgoing(let message):
                OutgoingMessageView(message: message) {
                  outgoing.retry(message.id, store: store)
                }
                .transition(.identity)
              }
            }
            // A new turn arrives as the reader's own sent bubble, so the whole turn rises
            // out of the composer; replies inside it then grow in on their own.
            .transition(MessagesStyle.bubbleInsertion(outgoing: true))
          }
          ForEach(current?.permissions ?? []) { permission in
            DecisionInlineCard(permission: permission) {
              activeDecision = permission
            }
            .disabled(!store.connected)
          }
          if let error = current?.interactionViewError {
            Text(error).font(MessagesStyle.caption).foregroundStyle(MessagesStyle.secondary)
          }
        }
        .animation(
          animateMessages ? MessagesStyle.bubbleEntranceAnimation : nil,
          value: messageStructure
        )
        .padding(.horizontal, NessaSpacing.sm).padding(.top, NessaSpacing.sm).padding(
          .bottom, NessaSpacing.sm)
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
        .messagesChatScrollEdges().scrollDismissesKeyboard(.immediately)
        .nessaTapDismissesKeyboard()
        // The pin has one owner, `readerScrolled`, and only the reader moves it. The thread's
        // own follow scrolls never do, even when content keeps growing under them and they
        // come to rest short of the bottom.
        .onScrollPhaseChange { _, phase, context in
          switch phase {
          case .interacting:
            readerScrolled = true
            layoutClock.readerDriving = true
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
        .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, offset in
          layoutClock.offset = offset
          // Coming near the top reads the messages before it.
          if readerScrolled && offset < MessagesStyle.earlierReach { readEarlier() }
        }
        .onScrollGeometryChange(for: CGFloat.self, of: Self.scrollRange) { old, new in
          // Messages read before the top arrived above the reader: what they were reading
          // stays where it was.
          if layoutClock.prepended {
            layoutClock.prepended = false
            if readerScrolled && new > old {
              position.scrollTo(y: layoutClock.offset + new - old)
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
          follow(animated: followAnimates)
        }
        .onChange(of: current != nil, initial: true) { _, loaded in
          hasLoadedHistory = loaded
        }
        // A page arrived above: the next growth is it, not a new message.
        .onChange(of: current?.messages.first.map(NessaConversationPoint.init(startOf:))) {
          old, new in
          if let old, let new,
            ThreadStart.prepended(old: old, new: new, in: current?.messages ?? [])
          {
            let replies = store.replyProjection(in: conversationID)
            if ThreadStart.drewBefore(
              old, in: current?.messages ?? [], shows: { shows($0, replies) })
            {
              layoutClock.prepended = true
            } else {
              // It added no height, so nothing scrolls to ask for the page before it.
              readEarlier()
            }
          }
        }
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
        .messagesTopGrain()
        .messagesFooterGrain(lit: working)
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

  /// One turn of the transcript: the person's message, the agent's replies, and the typing
  /// bubble while one is on its way.
  @ViewBuilder
  private func turnView(_ turn: NessaTurn, replies: ConversationReplies) -> some View {
    let turnMessages = replies.messages(in: turn.id)
    let incoming = turnMessages.filter { !$0.outgoing }.map(\.id)
    VStack(spacing: MessagesStyle.bubbleSpacing) {
      if let caption = store.retryCaption(turn.id, in: conversationID) {
        RetryCaptionLine(caption: caption)
      }
      ForEach(turnMessages) { message in
        ConversationMessageView(
          message: message, conversationID: conversationID,
          store: store, parent: replies.parent(of: message),
          replyCount: replies.count(for: message.id), arrivesWithTurn: true,
          onReply: { composer.reply = $0 }, onOpenThread: { composer.reply = $0 })
      }
      if turn.awaitsReply {
        // A new typing bubble per reply: it steps aside as the reply lands with its text
        // already in it, never as an empty bubble waiting for its words, and the next one
        // grows in beneath it.
        TypingIndicator()
          .id(Self.typingSlot(turn.id, incoming.count))
          .transition(MessagesStyle.typingTransition)
      }
      if let error = turn.error {
        Text(error).font(MessagesStyle.caption).foregroundStyle(MessagesStyle.danger)
      }
    }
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

  nonisolated private static func typingSlot(_ turn: String, _ reply: Int) -> String {
    "\(turn)#\(reply)"
  }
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
  /// Messages read before the top were just put above; the next growth is theirs.
  var prepended = false
  /// Until then, a scroll that comes to rest is the thread's own animated follow. A deadline,
  /// not a flag, because a follow with nowhere to go reports no phases and would leave a flag
  /// set, turning the reader's next status-bar tap into "ours".
  var followUntil = Date.distantPast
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
}
