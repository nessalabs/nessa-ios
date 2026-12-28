import Foundation
import Testing

@testable import NessaFeatures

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
  func hold(_ work: @MainActor () async -> Void) async {
    held += 1
    await work()
  }
}

@MainActor private struct Desk {
  let phone = Phone()
  let preferences = InMemoryChatPreferences()
  let gateways: GatewaysViewModel
  let alerts: WorkAlertsModel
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
      gateways: gateways, alerts: phone, background: phone, preferences: preferences,
      handoffPort: { _ in nil },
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
