import Foundation
import Testing

@testable import NessaFeatures
import NessaWorkCard

private let mac = GatewayID(rawValue: "mac")!

private func review(_ id: String, chat: String = "c1") -> WaitingReviews.Review {
  .init(conversationId: chat, executionId: "t1", permissionId: id, tool: "Bash", title: "Fix it")
}

@Test func onlyWhatChangedIsNews() {
  let handoff = Handoff(
    id: "h1", offered: true, side: .received, stage: .asked, person: "Ada", title: "A chat")
  let before = WorkMoment(reviews: [review("p1")], running: ["c1", "c2"], handoffs: [])
  let after = WorkMoment(reviews: [review("p2")], running: ["c3"], handoffs: [handoff])
  let news = WorkNews(from: before, to: after)
  #expect(news.asked == [review("p2")])
  #expect(news.settled == [review("p1")])
  // The first chat stopped to ask, which is told as a question and not as an end.
  #expect(news.ended == ["c2"])
  #expect(news.begun == ["c3"])
  #expect(news.offered == [handoff])
}

@Test func whatAConnectionStartsWithIsNoNews() {
  let handoff = Handoff(
    id: "h1", offered: true, side: .received, stage: .asked, person: "Ada", title: "A chat")
  let news = WorkNews(
    from: WorkMoment(), to: WorkMoment(reviews: [review("p1")], handoffs: [handoff]))
  #expect(news.asked.isEmpty)
  #expect(news.offered.isEmpty)
  // Losing the announcement is not an answer.
  #expect(WorkNews(from: WorkMoment(reviews: [review("p1")]), to: WorkMoment()).settled.isEmpty)
}

@Test func anAlertAsksWhatTheReviewAsks() {
  let permission = NessaPermission(
    review: "r1", executionId: "t1", permissionId: "p1", title: "Push 3 commits to GitHub?",
    toolName: "Bash", argumentsJson: #"{"command":"git push origin main"}"#,
    options: [
      .init(id: "allow_once", label: "Allow once", effect: "allow"),
      .init(id: "reject", label: "Deny", effect: "deny"),
    ])
  let alert = WorkAlert.review(review("p1"), asks: permission, in: "Fix it", at: mac)
  #expect(alert.title == "Push 3 commits to GitHub?")
  #expect(alert.detail == "Fix it")
  #expect(alert.body == "git push origin main")
  #expect(alert.review == "r1")
  #expect(alert.answers.map(\.label) == ["Allow once", "Deny"])
  #expect(alert.answers.map(\.allows) == [true, false])
  // Not read in time: it still says a chat waits, without answers it can't name.
  let unread = WorkAlert.review(review("p1"), asks: nil, in: nil, at: mac)
  #expect(unread.id == alert.id)
  #expect(unread.answers.isEmpty)
  #expect(unread.body == "Bash")
}

@MainActor private final class Phone: AlertPosting, BackgroundHolding {
  var answer = AlertPermission.allowed
  private(set) var posted: [WorkAlert] = []
  private(set) var withdrawn: [String] = []
  private(set) var asked = 0
  private(set) var held = 0
  var tap: (@MainActor (AlertTap) async -> Void)?
  var wanted: (@MainActor (RemoteAlert) -> Bool)?
  var found: (@MainActor (AlertAddress) -> Void)?
  private var decided = false
  func permission() -> AlertPermission { decided ? answer : .undecided }
  func ask() -> AlertPermission {
    asked += 1
    decided = true
    return answer
  }
  func post(_ alert: WorkAlert) { posted.append(alert) }
  func withdraw(_ ids: [String]) {
    withdrawn += ids
    posted.removeAll { ids.contains($0.id) }
  }
  func standing() -> [String] { posted.map(\.id) }
  func onTap(_ take: @escaping @MainActor (AlertTap) async -> Void) { tap = take }
  func onArrival(_ wanted: @escaping @MainActor (RemoteAlert) -> Bool) { self.wanted = wanted }
  func findAddress(_ take: @escaping @MainActor (AlertAddress) -> Void) { found = take }
  func hold(_ work: @MainActor () async -> Void) async {
    held += 1
    await work()
  }
}

@MainActor private final class LockScreen: WorkCardShowing {
  private(set) var shown = false
  private(set) var card: WorkCard?
  private(set) var until = Date.distantPast
  private(set) var rung: [String] = []
  /// Every card drawn without an alert.
  private(set) var drawn: [WorkCard] = []
  func show(_ card: WorkCard, until: Date, ringing: (title: String, words: String)?) {
    self.card = card
    self.until = until
    shown = true
    if let ringing { rung.append(ringing.words) } else { drawn.append(card) }
  }
  func end(leaving card: WorkCard?) {
    self.card = card
    shown = false
  }
  func settled() async {}
}

private actor Computer: PhoneAlertsGateway {
  private(set) var told: [AlertWish] = []
  private var failing = 0
  private var holding = false
  private var held: CheckedContinuation<Void, Never>?
  func fail(_ times: Int) { failing = times }
  /// The next wish stays on its way until it is let through.
  func hold() { holding = true }
  var holds: Bool { held != nil }
  func letThrough() {
    held?.resume()
    held = nil
  }
  func tell(_ wish: AlertWish) async throws {
    if failing > 0 {
      failing -= 1
      throw WorkRefusal.notOffered
    }
    if holding {
      holding = false
      await withCheckedContinuation { held = $0 }
    }
    told.append(wish)
  }
}

@MainActor private struct Desk {
  let computer = Computer()
  let phone = Phone()
  let preferences = InMemoryChatPreferences()
  let gateways: GatewaysViewModel
  let alerts: WorkAlertsModel
  let lock = LockScreen()
  var store: MessagesViewModel { gateways.current }

  init() async {
    gateways = GatewaysViewModel(
      registry: GatewayRegistry(), linkedProducts: nil, hostedProducts: nil,
      preferences: preferences,
      storeFactory: { _, admit, retired in
        MessagesViewModel(
          service: MessagingService(repository: MockRepository()),
          credentials: InMemoryCredentialStore(), preferences: InMemoryChatPreferences(),
          admit: admit, onConnectionRetired: retired)
      }, tasksFactory: { _ in TasksViewModel(service: nil) })
    alerts = WorkAlertsModel(
      gateways: gateways, alerts: phone, background: phone,
      card: WorkCardModel(
        showing: lock, changes: { _ in SampleChanges() }, pace: .init(look: .milliseconds(20))),
      preferences: preferences,
      handoffPort: { _ in nil }, remotePort: { [computer] _ in computer },
      pace: .init(
        rest: .milliseconds(20), grace: .seconds(2), reach: .seconds(1), step: .milliseconds(10)))
    await gateways.connectAddress("mock://alerts", credential: "", instance: "test")
  }
  func settle(_ done: () -> Bool) async {
    for _ in 0..<600 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
  }
}

@MainActor private func sends(_ desk: Desk) async throws -> String {
  let chat = try #require(desk.store.conversations.last?.id)
  await desk.settle { desk.store.waitingReviews != nil }
  #expect(await desk.store.send("Go on", to: chat))
  await desk.settle { desk.store.conversations.first { $0.id == chat }?.running == true }
  return chat
}

@Test @MainActor func aChatThatFinishesOutOfSightIsTold() async throws {
  let desk = await Desk()
  var opened: [WorkAlertsModel.Target] = []
  desk.alerts.start { opened.append($0) }
  let chat = try await sends(desk)
  await desk.settle { !desk.phone.posted.isEmpty }
  let alert = try #require(desk.phone.posted.first)
  #expect(desk.phone.posted.count == 1)
  #expect(alert.kind == .finished)
  #expect(alert.chat == chat)
  #expect(alert.body.hasPrefix("I’m here"))
  // Asked for once, when there was something to tell.
  #expect(desk.phone.asked == 1)
  let tap = AlertTap(gateway: alert.gateway.rawValue, chat: chat, review: nil, answer: nil)
  await desk.phone.tap?(tap)
  let id = GatewayItemID(gateway: alert.gateway, raw: chat)
  #expect(opened == [.chat(id)])
  desk.alerts.shown = [id]
  #expect(desk.phone.posted.isEmpty)
}

@Test(arguments: [true, false]) @MainActor
func aChatOnScreenOrAKindTurnedOffIsNotTold(_ looking: Bool) async throws {
  let desk = await Desk()
  desk.alerts.start { _ in }
  let gateway = try #require(desk.gateways.activeEntries.first).gatewayID
  if looking {
    let last = try #require(desk.store.conversations.last?.id)
    desk.alerts.shown = [GatewayItemID(gateway: gateway, raw: last)]
  } else {
    desk.alerts.set(.finished, false)
    #expect(desk.preferences.strings(forKey: "nessa.alerts.off") == ["finished"])
  }
  let chat = try await sends(desk)
  await desk.settle { desk.store.conversations.first { $0.id == chat }?.running == false }
  try await Task.sleep(for: .milliseconds(150))
  #expect(desk.phone.posted.isEmpty)
  #expect(desk.phone.asked == 0)
}

@Test @MainActor func anAlertFromAppleAboutTheChatOnScreenStaysQuiet() async throws {
  let desk = await Desk()
  desk.alerts.start { _ in }
  let gateway = try #require(desk.gateways.activeEntries.first).gatewayID
  desk.alerts.shown = [GatewayItemID(gateway: gateway, raw: "c1")]
  func shows(_ chat: String?) throws -> Bool? {
    let named: [String: Any?] = [
      "kind": "finished", "computer": gateway.rawValue, "thing": "t", "chat": chat,
    ]
    return desk.phone.wanted?(try #require(RemoteAlert(named.compactMapValues { $0 })))
  }
  #expect(try shows("c1") == false)
  #expect(try shows("c2") == true)
  #expect(try shows(nil) == true)
  await desk.alerts.left()
  #expect(try shows("c1") == true)
  // A kind turned off a moment ago may still be on its way.
  desk.alerts.set(.finished, false)
  #expect(try shows("c2") == false)
}

@Test @MainActor func leavingTheAppListensUntilTheChatFinished() async throws {
  let desk = await Desk()
  desk.alerts.start { _ in }
  _ = try await sends(desk)
  await desk.alerts.left()
  #expect(desk.phone.held == 1)
  // The question may only be put on screen, so away from it nothing is asked or shown.
  #expect(desk.phone.asked == 0)
  #expect(!desk.store.connected)
}

@Test @MainActor func anAnswerOnTheLockScreenReachesTheReview() async throws {
  let desk = await Desk()
  desk.alerts.start { _ in }
  await desk.settle { desk.store.waitingReviews?.reviews.isEmpty == false }
  let waiting = try #require(desk.store.waitingReviews?.reviews.first)
  let asked = try #require(
    await desk.store.service.read(waiting.conversationId).permissions.first)
  let gateway = try #require(desk.gateways.activeEntries.first).gatewayID.rawValue
  func answer(_ option: String) async {
    await desk.phone.tap?(
      AlertTap(
        gateway: gateway, chat: waiting.conversationId, review: asked.review, answer: option))
  }
  await answer("gone")
  #expect(desk.phone.posted.map(\.title) == ["Your answer wasn’t sent"])
  await answer("reject")
  await desk.settle { desk.store.waitingReviews?.reviews.contains(waiting) == false }
  #expect(desk.store.waitingReviews?.reviews.contains(waiting) == false)
  // Given a second time, there is nothing left to answer and nothing to say.
  await answer("reject")
  #expect(desk.phone.posted.count == 1)
}

@Test @MainActor func anOfferOpensItsHandoff() async {
  let desk = await Desk()
  var opened: [WorkAlertsModel.Target] = []
  desk.alerts.start { opened.append($0) }
  let offer = Handoff(
    id: "h1", offered: true, side: .received, stage: .asked, person: "Ada", title: "A chat")
  let gateway = desk.gateways.currentGatewayID
  let alert = WorkAlert.handoff(offer, at: gateway)
  await desk.phone.tap?(
    AlertTap(gateway: gateway.rawValue, chat: alert.chat, handoff: alert.handoff))
  #expect(opened == [.handoff("h1", on: gateway)])
}

@Test @MainActor func theComputerHearsWhatThePhoneWantsFromApple() async throws {
  let desk = await Desk()
  func told(_ count: Int) async -> [AlertWish] {
    for _ in 0..<400 where await desk.computer.told.count < count {
      try? await Task.sleep(for: .milliseconds(5))
    }
    return await desk.computer.told
  }
  desk.alerts.start { _ in }
  await desk.settle { desk.store.waitingReviews != nil }
  // Before the person was asked, and before Apple named the phone, there is nothing to tell.
  #expect(desk.phone.found == nil)
  await desk.alerts.askPermission()
  let address = AlertAddress(token: Data([0, 0xAB]), environment: .production)
  #expect(address.token == "00ab")
  #expect(await desk.computer.told.isEmpty)
  desk.phone.found?(address)
  let all = Set(WorkAlert.Kind.allCases)
  #expect(await told(1) == [.alerts(at: address, about: all)])
  // The same again is no news to the computer.
  desk.phone.found?(address)
  desk.alerts.set(.finished, false)
  #expect(await told(2).last == .alerts(at: address, about: all.subtracting([.finished])))
  for kind in all { desk.alerts.set(kind, false) }
  #expect(await told(3).last == .nothing)
  #expect(await desk.computer.told.count == 3)
}

@Test @MainActor func aComputerThatMissedItIsToldOnTheNextConnection() async throws {
  let desk = await Desk()
  await desk.computer.fail(9)
  desk.alerts.start { _ in }
  await desk.settle { desk.store.waitingReviews != nil }
  await desk.alerts.askPermission()
  desk.phone.found?(AlertAddress(token: Data([1]), environment: .development))
  try await Task.sleep(for: .milliseconds(50))
  #expect(await desk.computer.told.isEmpty)
  await desk.alerts.left()
  await desk.settle { !desk.store.connected }
  await desk.computer.fail(0)
  await desk.alerts.entered()
  await desk.gateways.connectAddress("mock://alerts", credential: "", instance: "test")
  for _ in 0..<400 where await desk.computer.told.isEmpty {
    try? await Task.sleep(for: .milliseconds(5))
  }
  #expect(await desk.computer.told.count == 1)
}

@Test @MainActor func aWishOnItsWayIsNotOvertakenByTheNextConnection() async throws {
  let desk = await Desk()
  await desk.computer.hold()
  desk.alerts.start { _ in }
  await desk.settle { desk.store.waitingReviews != nil }
  await desk.alerts.askPermission()
  let address = AlertAddress(token: Data([1]), environment: .development)
  desk.phone.found?(address)
  for _ in 0..<400 where await !desk.computer.holds {
    try? await Task.sleep(for: .milliseconds(5))
  }
  for kind in WorkAlert.Kind.allCases { desk.alerts.set(kind, false) }
  await desk.alerts.left()
  await desk.settle { !desk.store.connected }
  await desk.alerts.entered()
  await desk.gateways.connectAddress("mock://alerts", credential: "", instance: "test")
  await desk.settle { desk.store.waitingReviews != nil }
  try await Task.sleep(for: .milliseconds(50))
  #expect(await desk.computer.told.isEmpty)
  await desk.computer.letThrough()
  for _ in 0..<400 where await desk.computer.told.count < 2 {
    try? await Task.sleep(for: .milliseconds(5))
  }
  #expect(
    await desk.computer.told == [
      .alerts(at: address, about: Set(WorkAlert.Kind.allCases)), .nothing,
    ])
}

@Test func anAlertThroughAppleStandsForThePhonesOwn() throws {
  func remote(_ kind: String, chat: String?, thing: String) -> RemoteAlert? {
    var named: [String: Any] = ["kind": kind, "computer": "mac", "thing": thing, "chat": NSNull()]
    if let chat { named["chat"] = chat }
    return RemoteAlert(named)
  }
  let asked = remote("needs_you", chat: "c1", thing: "c1/t1/p1")
  #expect(asked?.id == WorkAlert.reviewID(review("p1"), at: mac))
  #expect(asked?.kind == .needsYou)
  #expect(asked?.tap == AlertTap(gateway: "mac", chat: "c1"))
  #expect(remote("failed", chat: "c1", thing: "c1")?.id == WorkAlert.endedID("c1", at: mac))
  let offer = Handoff(
    id: "h1", offered: true, side: .received, stage: .asked, person: "Ada", title: "A chat")
  let offered = remote("handoff", chat: nil, thing: "h1")
  #expect(offered?.id == WorkAlert.handoff(offer, at: mac).id)
  #expect(offered?.tap == AlertTap(gateway: "mac", chat: nil, handoff: "h1"))
  #expect(remote("something new", chat: "c1", thing: "c1") == nil)
}

@Test func theProfileSaysWhichWayAppleReachesThePhone() {
  func profile(_ word: String) -> Data {
    Data([0x30, 0x82, 0xFF])
      + Data("<key>aps-environment</key>\n\t\t<string>\(word)</string>".utf8)
  }
  #expect(AlertAddress.Environment(profile: profile("development")) == .development)
  #expect(AlertAddress.Environment(profile: profile("production")) == .production)
  #expect(AlertAddress.Environment(profile: nil) == .production)
}

private func row(_ chat: String, _ state: WorkCard.Row.State) -> WorkCard.Row {
  WorkCard.Row(gateway: "mac", chat: chat, title: chat, state: state, words: "")
}

@Test func theCardPutsWhoeverNeedsThePersonFirst() {
  let card = WorkCard([
    row("a", .finished), row("b", .working), row("c", .waiting), row("d", .working),
  ])
  #expect(card.rows.map(\.chat) == ["c", "b", "d"])
  #expect(card.more == 1)
}

@Test func aRowsAddressLeadsBackToItsChat() throws {
  let link = WorkCardLink(gateway: "mac &?", chat: "c1")
  #expect(WorkCardLink(try #require(link.url)) == link)
  #expect(WorkCardLink(URL(string: "https://nessa.app")!) == nil)
}

@Test func aRowSaysTheStepItIsOnByThePhonesClock() {
  var row = row("a", .working)
  let turn = NessaTurn(
    executionId: "t", userText: "", status: "running", error: nil, parts: [],
    tools: [
      NessaTool(
        executionId: "t", toolId: "1", title: "Read", kind: "read", status: "running",
        input: #"{"path":"src/pane.ts"}"#, startedAtMs: 940_000)
    ])
  var view = NessaConversationView(
    conversationId: "a", messages: [turn], permissions: [], truncated: false,
    interactionViewError: nil, runtime: NessaRuntime(agent: "codex"))
  view.serverNowMs = 1_000_000
  let now = Date(timeIntervalSince1970: 5000)
  row.take(view, now: now)
  #expect(row.words == "Reading pane.ts")
  #expect(row.agent == "codex")
  #expect(row.since == now.addingTimeInterval(-60))
  view.serverNowMs = 1_010_000
  row.take(view, now: now.addingTimeInterval(9.7))
  #expect(row.since == now.addingTimeInterval(-60), "a quicker answer doesn't restart the clock")
}

@Test @MainActor func aChatThatFinishesWhileAwayIsToldOnTheCardAlone() async throws {
  let desk = await Desk()
  desk.alerts.start { _ in }
  _ = await desk.phone.ask()
  await desk.alerts.readPermission()
  _ = try await sends(desk)
  await desk.settle { desk.lock.shown }
  #expect(desk.lock.card?.rows.map(\.state) == [.working])
  await desk.alerts.left()
  #expect(desk.lock.rung == ["Finished"])
  #expect(desk.phone.posted.isEmpty)
  // Once more when the app left the screen, and then only what changed.
  #expect(zip(desk.lock.drawn, desk.lock.drawn.dropFirst()).filter(==).count <= 1)
  // It stays as a last word, and goes once the person is back.
  let last = try #require(desk.lock.card?.rows.first)
  #expect(last.state == .finished)
  #expect(last.words.hasPrefix("Finished, "))
  #expect(last.since == nil)
}

@Test @MainActor func theCardGoesWhenNothingWorksInAnOpenApp() async throws {
  let desk = await Desk()
  desk.alerts.start { _ in }
  _ = try await sends(desk)
  await desk.settle { desk.lock.shown }
  await desk.settle { !desk.lock.shown }
  #expect(desk.lock.card == nil)
}

@Test(arguments: [
  ("completed", false), ("failed", true), ("unresolved", true), ("cancelled", nil),
  ("running", nil),
])
func aTurnEndsAsTheComputerSaysItDid(status: String, failed: Bool?) {
  let turn = { (id: String, status: String) in
    NessaTurn(executionId: id, userText: "", status: status, error: nil, parts: [])
  }
  // What was sent into the turn while it ran comes after it.
  let view = NessaConversationView(
    conversationId: "a", messages: [turn("t", status), turn("s", "injected")], permissions: [],
    truncated: false, interactionViewError: nil, runtime: nil)
  #expect(view.latestTurn?.id == "t")
  #expect(view.latestTurn?.outcome == failed)
}
