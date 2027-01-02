import Foundation

#if os(iOS)
  import UIKit
  import UserNotifications

  /// Alerts through the phone's notification center.
  @MainActor final class SystemAlerts: NSObject, AlertPosting, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private let clearing = AlertClearing { ids in
      let center = UNUserNotificationCenter.current()
      center.removePendingNotificationRequests(withIdentifiers: ids)
      center.removeDeliveredNotifications(withIdentifiers: ids)
    }
    private var take: (@MainActor (AlertTap) async -> Void)?
    private var wanted: (@MainActor (RemoteAlert) -> Bool)?
    /// The alerts being put together, each by its latest attempt; withdrawn ones are gone.
    private var posting: [Data: UUID] = [:]
    /// A tap that opened the app, until somebody takes taps.
    private var waiting: [CheckedContinuation<Void, Never>] = []

    override init() {
      super.init()
      center.delegate = self
    }

    func permission() async -> AlertPermission {
      switch await center.notificationSettings().authorizationStatus {
      case .notDetermined: .undecided
      case .denied: .denied
      default: .allowed
      }
    }

    func ask() async -> AlertPermission {
      _ = try? await center.requestAuthorization(options: [.alert, .sound])
      return await permission()
    }

    func post(_ alert: WorkAlert) async {
      let (key, attempt) = (Data(alert.id.utf8), UUID())
      posting[key] = attempt
      defer { if posting[key] == attempt { posting[key] = nil } }
      let content = UNMutableNotificationContent()
      content.title = alert.title
      content.subtitle = alert.detail
      content.body = alert.body
      content.sound = .default
      content.threadIdentifier = "\(alert.gateway.rawValue)/\(alert.chat ?? alert.id)"
      content.userInfo = Self.info(alert)
      if alert.review != nil, !alert.answers.isEmpty {
        content.categoryIdentifier = await category(for: alert.answers)
      }
      await clearing.settled()
      guard posting[key] == attempt else { return }
      try? await center.add(
        UNNotificationRequest(identifier: alert.id, content: content, trigger: nil))
      if posting[key] == nil { clearing.clear([alert.id]) }
      // Only now, so one that Apple brought meanwhile goes too.
      await withdrawRemote([alert.id])
    }

    func withdraw(_ ids: [String]) {
      guard !ids.isEmpty else { return }
      for id in ids { posting[Data(id.utf8)] = nil }
      clearing.clear(ids)
      Task { await withdrawRemote(ids) }
    }

    /// Apple names its alerts by itself, so they are found by what they are about. Names are
    /// compared as bytes, as a computer's id is.
    private func withdrawRemote(_ ids: [String]) async {
      let about = Set(ids.map { Data($0.utf8) })
      let gone = await center.deliveredNotifications().map(\.request).filter {
        Self.remote($0).map { about.contains(Data($0.id.utf8)) } == true
      }
      clearing.clear(gone.map(\.identifier))
    }

    func standing() async -> [String] {
      await center.deliveredNotifications().map(\.request).map {
        Self.remote($0)?.id ?? $0.identifier
      }
    }

    func findAddress(_ take: @escaping @MainActor (AlertAddress) -> Void) {
      let environment = AlertAddress.Environment.ofThisApp
      NessaAppDelegate.took = { take(AlertAddress(token: $0, environment: environment)) }
      UIApplication.shared.registerForRemoteNotifications()
    }

    private nonisolated static func remote(_ request: UNNotificationRequest) -> RemoteAlert? {
      (request.content.userInfo["nessa"] as? [String: Any]).flatMap(RemoteAlert.init)
    }

    func onTap(_ take: @escaping @MainActor (AlertTap) async -> Void) {
      self.take = take
      for tap in waiting { tap.resume() }
      waiting = []
    }

    func onArrival(_ wanted: @escaping @MainActor (RemoteAlert) -> Bool) {
      self.wanted = wanted
    }

    /// The buttons are the review's own options, so each set of them is a category.
    private func category(for answers: [WorkAlert.Answer]) async -> String {
      let id = answers.map { "\($0.id)=\($0.label)" }.joined(separator: "&")
      var known = await center.notificationCategories()
      guard !known.contains(where: { $0.identifier == id }) else { return id }
      known.insert(
        UNNotificationCategory(
          identifier: id,
          actions: answers.map {
            UNNotificationAction(
              identifier: $0.id, title: $0.label, options: $0.allows ? .authenticationRequired : [])
          }, intentIdentifiers: []))
      center.setNotificationCategories(known)
      return id
    }

    private enum Key { static let gateway = "gateway", chat = "chat", review = "review", handoff = "handoff" }
    private static func info(_ alert: WorkAlert) -> [String: String] {
      var info = [Key.gateway: alert.gateway.rawValue]
      info[Key.chat] = alert.chat
      info[Key.review] = alert.review
      info[Key.handoff] = alert.handoff
      return info
    }

    nonisolated func userNotificationCenter(
      _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
      if let remote = Self.remote(notification.request) {
        if await wanted?(remote) == false { return [] }
        // The phone told it already, in more words.
        let told = await center.deliveredNotifications().map(\.request.identifier)
        if told.contains(where: { $0.utf8.elementsEqual(remote.id.utf8) }) { return [] }
      }
      return [.banner, .list]
    }

    nonisolated func userNotificationCenter(
      _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
      let action = response.actionIdentifier
      guard action != UNNotificationDismissActionIdentifier else { return }
      if let remote = Self.remote(response.notification.request) {
        return await deliver(remote.tap)
      }
      let info = response.notification.request.content.userInfo
      guard let gateway = info[Key.gateway] as? String else { return }
      await deliver(
        AlertTap(
          gateway: gateway, chat: info[Key.chat] as? String, review: info[Key.review] as? String,
          handoff: info[Key.handoff] as? String,
          answer: action == UNNotificationDefaultActionIdentifier ? nil : action))
    }

    private func deliver(_ tap: AlertTap) async {
      if take == nil { await withCheckedContinuation { waiting.append($0) } }
      await take?(tap)
    }
  }

  /// Hears where Apple finds the phone, which only an app delegate is told.
  public final class NessaAppDelegate: NSObject, UIApplicationDelegate {
    @MainActor static var took: ((Data) -> Void)?
    public func application(
      _ application: UIApplication,
      didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) { Self.took?(deviceToken) }
  }

  struct SystemBackgroundTime: BackgroundHolding {
    func hold(_ work: @MainActor () async -> Void) async {
      let held = Held()
      held.begin()
      await work()
      held.end()
    }

    @MainActor private final class Held {
      private var id = UIBackgroundTaskIdentifier.invalid
      func begin() {
        id = UIApplication.shared.beginBackgroundTask(withName: "nessa.work") { self.end() }
      }
      func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
      }
    }
  }
#endif

/// Where the phone shows no alerts: tests, and the Mac the package is built on.
@MainActor final class SilentAlerts: AlertPosting {
  func permission() async -> AlertPermission { .denied }
  func ask() async -> AlertPermission { .denied }
  func post(_ alert: WorkAlert) async {}
  func withdraw(_ ids: [String]) {}
  func standing() async -> [String] { [] }
  func onTap(_ take: @escaping @MainActor (AlertTap) async -> Void) {}
  func onArrival(_ wanted: @escaping @MainActor (RemoteAlert) -> Bool) {}
  func findAddress(_ take: @escaping @MainActor (AlertAddress) -> Void) {}
}

extension AlertAddress.Environment {
  static var ofThisApp: Self {
    #if targetEnvironment(simulator)
      .development
    #else
      Self(
        profile: Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
          .flatMap { try? Data(contentsOf: $0) })
    #endif
  }

  /// The way the app was installed is in its profile: signed data around a readable list. The
  /// App Store takes the profile away.
  init(profile: Data?) {
    let words = profile.map { String(decoding: $0, as: UTF8.self) } ?? ""
    let after = words.range(of: "<key>aps-environment</key>").map { words[$0.upperBound...] }
    self =
      after?.prefix(64).contains("<string>development</string>") == true
      ? .development : .production
  }
}

struct NoBackgroundTime: BackgroundHolding {
  func hold(_ work: @MainActor () async -> Void) async { await work() }
}
