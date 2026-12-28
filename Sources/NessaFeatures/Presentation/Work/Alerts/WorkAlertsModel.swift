import Foundation
import NessaWorkCard

/// Tells the person what happens in their chats while they look elsewhere, for as long as the
/// phone is connected: while the app is open, and a little after it left the screen.
@Observable @MainActor final class WorkAlertsModel {
  /// Where an alert that was tapped leads.
  enum Target: Equatable { case chat(GatewayItemID), handoff(String, on: GatewayID) }
  private(set) var permission = AlertPermission.undecided {
    didSet {
      guard permission != oldValue else { return }
      if permission == .allowed {
        alerts.findAddress { [weak self] in
          self?.address = $0
          self?.tellWish()
        }
      }
      tellWish()
    }
  }
  private(set) var kinds: Set<WorkAlert.Kind>
  /// The chats on screen; there is nothing to tell about what is being looked at.
  @ObservationIgnored var shown: Set<GatewayItemID> = [] {
    didSet { alerts.withdraw(shown.map { WorkAlert.endedID($0.raw, at: $0.gateway) }) }
  }
  /// Whether the app is on screen.
  @ObservationIgnored private var active = true
  @ObservationIgnored private var open: ((Target) -> Void)?
  @ObservationIgnored private var moments: [GatewayID: WorkMoment] = [:]
  @ObservationIgnored private var handoffWatches: [GatewayID: Task<Void, Never>] = [:]
  /// Alerts being put together, so the app stays awake until they are out.
  @ObservationIgnored private var telling = 0
  private var handoffs: [GatewayID: [Handoff]] = [:]
  @ObservationIgnored private var address: AlertAddress?
  /// What each computer was told on this connection to send through Apple.
  @ObservationIgnored private var told: [GatewayID: AlertWish] = [:]
  @ObservationIgnored private var wishes: [GatewayID: Task<Void, Never>] = [:]

  private let gateways: GatewaysViewModel
  private let alerts: any AlertPosting
  private let background: any BackgroundHolding
  private let card: WorkCardModel
  private let preferences: any ChatPreferences
  private let handoffPort: (MessagesViewModel) -> (any HandoffsGateway)?
  private let remotePort: (MessagesViewModel) -> (any PhoneAlertsGateway)?
  private let pace: Pace

  struct Pace {
    /// How long a chat has to rest before it counts as finished: a queued message starts it
    /// again at once.
    var rest = Duration.seconds(2)
    /// How long the app keeps listening once it left the screen; the phone allows about 30.
    var grace = Duration.seconds(25)
    /// How long an answer from the Lock Screen may take to find its computer.
    var reach = Duration.seconds(20)
    var step = Duration.milliseconds(250)
  }
  private static let offKey = "nessa.alerts.off"

  init(
    gateways: GatewaysViewModel, alerts: any AlertPosting, background: any BackgroundHolding,
    card: WorkCardModel, preferences: any ChatPreferences,
    handoffPort: @escaping (MessagesViewModel) -> (any HandoffsGateway)?,
    remotePort: @escaping (MessagesViewModel) -> (any PhoneAlertsGateway)? = { _ in nil },
    pace: Pace = Pace()
  ) {
    self.gateways = gateways
    self.alerts = alerts
    self.background = background
    self.card = card
    self.preferences = preferences
    self.handoffPort = handoffPort
    self.remotePort = remotePort
    self.pace = pace
    let off = Set(preferences.strings(forKey: Self.offKey) ?? [])
    kinds = Set(WorkAlert.Kind.allCases.filter { !off.contains($0.rawValue) })
  }

  /// Begins telling; `open` shows what a tapped alert is about.
  func start(open: @escaping (Target) -> Void) {
    let started = self.open != nil
    self.open = open
    guard !started else { return }
    alerts.onTap { [weak self] in await self?.take($0) }
    alerts.onArrival { [weak self] in
      guard let self else { return true }
      return kinds.contains($0.kind) && !looking(at: $0.tap.chat, on: $0.tap.gateway)
    }
    follow()
  }

  func set(_ kind: WorkAlert.Kind, _ on: Bool) {
    if on { kinds.insert(kind) } else { kinds.remove(kind) }
    let off = WorkAlert.Kind.allCases.filter { !kinds.contains($0) }.map(\.rawValue)
    preferences.save(off, forKey: Self.offKey)
    tellWish()
  }

  func readPermission() async { permission = await alerts.permission() }
  func askPermission() async { permission = await alerts.ask() }

  func entered() async {
    active = true
    card.entered()
    await readPermission()
    await gateways.setForeground(true)
  }

  /// The app left the screen: it keeps listening while something runs, then lets go.
  func left() async {
    active = false
    card.left()
    await background.hold {
      let end = ContinuousClock.now + pace.grace
      while busy, !Task.isCancelled, ContinuousClock.now < end {
        try? await Task.sleep(for: pace.step)
      }
      guard !Task.isCancelled else { return }
      await card.rest()
      await gateways.setForeground(false)
    }
  }
  private var busy: Bool {
    telling > 0 || card.busy || moments.values.contains { !$0.running.isEmpty }
  }

  // MARK: Following

  private func follow() {
    let now = withObservationTracking {
      read()
    } onChange: { [weak self] in
      Task { @MainActor in self?.follow() }
    }
    for (gateway, _) in moments where now[gateway] == nil { forget(gateway) }
    for (gateway, at) in now {
      if let before = moments[gateway] {
        guard before != at.moment else { continue }
        moments[gateway] = at.moment
        tell(WorkNews(from: before, to: at.moment), of: at.store, at: gateway)
        if before.reviews == nil { tidy(at.moment, at: gateway) }
      } else {
        moments[gateway] = at.moment
        watchHandoffs(of: at.store, at: gateway)
        tellWish(to: at.store, at: gateway)
        tidy(at.moment, at: gateway)
      }
    }
    card.follow(now.flatMap { atWork($1, at: $0) }, at: Set(now.keys))
  }

  /// The chats for the card. One that stopped to ask stays on it, but one that has long waited
  /// doesn't put it up.
  private func atWork(_ now: (store: MessagesViewModel, moment: WorkMoment), at gateway: GatewayID)
    -> [WorkCardModel.Chat]
  {
    let waiting = Set((now.moment.reviews ?? []).map(\.conversationId))
    return now.store.conversations.compactMap { chat in
      let id = GatewayItemID(gateway: gateway, raw: chat.id)
      let waits = waiting.contains(chat.id)
      guard chat.running || waits && card.lists(id) else { return nil }
      return WorkCardModel.Chat(
        id: id, store: now.store, title: chat.title ?? "Your chat", waiting: waits)
    }
  }

  private func read() -> [GatewayID: (store: MessagesViewModel, moment: WorkMoment)] {
    var now: [GatewayID: (store: MessagesViewModel, moment: WorkMoment)] = [:]
    for (gateway, store) in gateways.activeEntries
    where store.connected && store.conversationAuthorityReady {
      now[gateway] = (
        store,
        WorkMoment(
          reviews: store.announcedWaits,
          running: Set(store.conversations.lazy.filter(\.running).map(\.id)),
          handoffs: handoffs[gateway])
      )
    }
    return now
  }

  private func forget(_ gateway: GatewayID) {
    moments[gateway] = nil
    told[gateway] = nil
    // Kept, so the next connection's wish waits for one still on its way.
    wishes[gateway]?.cancel()
    handoffWatches.removeValue(forKey: gateway)?.cancel()
    if handoffs[gateway] != nil { handoffs[gateway] = nil }
  }

  /// Takes away alerts about reviews that were answered while the phone wasn't listening.
  private func tidy(_ moment: WorkMoment, at gateway: GatewayID) {
    guard let reviews = moment.reviews else { return }
    let waiting = Set(reviews.map { WorkAlert.reviewID($0, at: gateway) })
    let prefix = WorkAlert.reviewPrefix(at: gateway)
    Task {
      let gone = await alerts.standing().filter { $0.hasPrefix(prefix) && !waiting.contains($0) }
      if !gone.isEmpty { alerts.withdraw(gone) }
    }
  }

  private func watchHandoffs(of store: MessagesViewModel, at gateway: GatewayID) {
    guard let port = handoffPort(store) else { return }
    handoffWatches[gateway] = Task { [weak self] in
      let changes = await port.changes()
      await self?.readHandoffs(from: port, at: gateway)
      for await _ in changes { await self?.readHandoffs(from: port, at: gateway) }
    }
  }

  private func readHandoffs(from port: any HandoffsGateway, at gateway: GatewayID) async {
    guard let read = try? await port.handoffs(), read.trouble == nil, !Task.isCancelled else {
      return
    }
    handoffs[gateway] = read.items
  }

  // MARK: Alerts through Apple

  /// Nil until it is known: a computer is told nothing before the person was asked.
  private var wish: AlertWish? {
    switch permission {
    case .undecided: nil
    case .denied: .nothing
    case .allowed: kinds.isEmpty ? .nothing : address.map { .alerts(at: $0, about: kinds) }
    }
  }

  private func tellWish() {
    for (gateway, store) in gateways.activeEntries where moments[gateway] != nil {
      tellWish(to: store, at: gateway)
    }
  }

  /// One after another, so the last choice is the one the computer keeps. What didn't get there
  /// is told on the next connection.
  private func tellWish(to store: MessagesViewModel, at gateway: GatewayID) {
    guard let port = remotePort(store) else { return }
    let earlier = wishes[gateway]
    wishes[gateway] = Task { [weak self] in
      await earlier?.value
      guard !Task.isCancelled, let wish = self?.wish, self?.told[gateway] != wish,
        (try? await port.tell(wish)) != nil, !Task.isCancelled
      else { return }
      self?.told[gateway] = wish
    }
  }

  // MARK: Telling

  private func tell(_ news: WorkNews, of store: MessagesViewModel, at gateway: GatewayID) {
    let over =
      news.settled.map { WorkAlert.reviewID($0, at: gateway) }
      + news.begun.map { WorkAlert.endedID($0, at: gateway) }
    if !over.isEmpty { alerts.withdraw(over) }
    for review in news.asked {
      tell {
        let chat = review.conversationId
        let asks = await self.permission(of: review, in: store)
        guard store.announcedWaits?.contains(review) == true else { return nil }
        return .review(
          review, asks: asks,
          in: store.conversations.first { $0.id == chat }?.title ?? review.title, at: gateway)
      }
    }
    for chat in news.ended {
      tell { await self.ended(chat, in: store, at: gateway) }
    }
    for handoff in news.offered { tell { .handoff(handoff, at: gateway) } }
  }

  private func tell(_ make: @escaping @MainActor () async -> WorkAlert?) {
    telling += 1
    Task {
      defer { telling -= 1 }
      guard let alert = await make(), kinds.contains(alert.kind),
        !looking(at: alert.chat, on: alert.gateway.rawValue)
      else { return }
      // Asked the first time there is something to tell, when it is clear what it is for.
      if permission == .undecided { permission = await alerts.permission() }
      if permission == .undecided, active { permission = await alerts.ask() }
      guard permission == .allowed, !card.ring(alert) else { return }
      await alerts.post(alert)
    }
  }

  private func looking(at chat: String?, on gateway: String) -> Bool {
    guard active, let chat else { return false }
    return shown.contains {
      $0.raw.utf8.elementsEqual(chat.utf8)
        && $0.gateway.rawValue.utf8.elementsEqual(gateway.utf8)
    }
  }

  private func permission(of review: WaitingReviews.Review, in store: MessagesViewModel) async
    -> NessaPermission?
  {
    let chat = review.conversationId
    if let ask = store.ask(in: chat), review.matches(ask) { return ask }
    if let known = store.views[chat]?.permissions.first(where: review.matches) { return known }
    return try? await store.service.read(chat).permissions.first(where: review.matches)
  }

  /// How the chat's last turn went, once it stays at rest. A turn the person stopped, or one
  /// the computer tries again by itself, is nothing to tell.
  private func ended(_ id: String, in store: MessagesViewModel, at gateway: GatewayID) async
    -> WorkAlert?
  {
    try? await Task.sleep(for: pace.rest)
    guard let chat = store.conversations.first(where: { $0.id == id }), !chat.running, chat.waits.isEmpty
    else { return nil }
    let turn = try? await store.service.read(id).latestTurn
    guard let turn else { return .ended(chat, failed: nil, at: gateway) }
    guard let failed = turn.outcome else { return nil }
    return .ended(chat, failed: failed ? turn.error ?? "" : nil, at: gateway)
  }

  // MARK: Answering

  /// Opens the chat a row of the Lock Screen's card leads to.
  func open(_ link: URL) {
    guard let link = WorkCardLink(link) else { return }
    Task {
      await take(AlertTap(gateway: link.gateway, chat: link.chat, review: nil, answer: nil))
    }
  }

  private func take(_ tap: AlertTap) async {
    guard let answer = tap.answer, let review = tap.review, let chat = tap.chat else {
      guard let gateway = await reach(tap.gateway, live: false)?.gateway else { return }
      if let handoff = tap.handoff {
        open?(.handoff(handoff, on: gateway))
      } else if let chat = tap.chat {
        open?(.chat(GatewayItemID(gateway: gateway, raw: chat)))
      }
      return
    }
    if !active { await gateways.setForeground(true) }
    if let words = await send(answer, to: review, in: chat, at: tap.gateway) {
      let gateway = gateways.activeEntries.first { $0.gatewayID.rawValue == tap.gateway }?.gatewayID
      if let gateway = gateway ?? GatewayID(rawValue: tap.gateway) {
        await alerts.post(
          WorkAlert(
            id: "unsent/\(tap.gateway)/\(review)", kind: .needsYou, gateway: gateway, chat: chat,
            title: "Your answer wasn’t sent", body: words))
      }
    }
    if !active { await left() }
  }

  /// Sends an answer given on the Lock Screen; what went wrong, in plain words, if it didn't go.
  private func send(_ answer: String, to review: String, in chat: String, at gateway: String) async
    -> String?
  {
    guard let store = await reach(gateway)?.store else { return "Open Nessa to answer." }
    guard let view = try? await store.service.read(chat) else { return "Open Nessa to answer." }
    // Answered elsewhere in the meantime: nothing waits any more.
    // An ask stands on the list, which a phone just woken may not have read yet.
    if !view.reviews.contains(where: { $0.review == review }) { try? await store.refreshList() }
    let asks = view.permissions + [store.ask(in: chat)].compactMap(\.self)
    guard let permission = asks.first(where: { $0.review == review }) else {
      return view.reviews.contains { $0.review == review } ? "Open Nessa to answer." : nil
    }
    guard let option = permission.options.first(where: { $0.id == answer }) else {
      return "Open Nessa to answer."
    }
    if case .failed(let words) = await store.answer(permission, option: option, in: chat) {
      return words
    }
    return nil
  }

  /// The computer `raw` names, once the phone knows it, and `live` once it is connected.
  private func reach(_ raw: String, live: Bool = true) async
    -> (gateway: GatewayID, store: MessagesViewModel)?
  {
    let end = ContinuousClock.now + pace.reach
    while !Task.isCancelled {
      if let found = gateways.activeEntries.first(where: { $0.gatewayID.rawValue == raw }),
        !live || (found.store.connected && found.store.conversationAuthorityReady)
      {
        return (found.gatewayID, found.store)
      }
      guard ContinuousClock.now < end else { return nil }
      try? await Task.sleep(for: pace.step)
    }
    return nil
  }
}
