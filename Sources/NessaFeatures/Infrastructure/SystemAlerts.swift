import Foundation

#if os(iOS)
  import UIKit
  import UserNotifications

  /// Alerts through the phone's notification center.
  @MainActor final class SystemAlerts: NSObject, AlertPosting, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private var take: (@MainActor (AlertTap) async -> Void)?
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
      try? await center.add(
        UNNotificationRequest(identifier: alert.id, content: content, trigger: nil))
    }

    func withdraw(_ ids: [String]) {
      center.removePendingNotificationRequests(withIdentifiers: ids)
      center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    func standing() async -> [String] {
      await center.deliveredNotifications().map(\.request.identifier)
    }

    func onTap(_ take: @escaping @MainActor (AlertTap) async -> Void) {
      self.take = take
      for tap in waiting { tap.resume() }
      waiting = []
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
    ) async -> UNNotificationPresentationOptions { [.banner, .list] }

    nonisolated func userNotificationCenter(
      _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
      let info = response.notification.request.content.userInfo
      guard let gateway = info[Key.gateway] as? String else { return }
      let action = response.actionIdentifier
      guard action != UNNotificationDismissActionIdentifier else { return }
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
}

struct NoBackgroundTime: BackgroundHolding {
  func hold(_ work: @MainActor () async -> Void) async { await work() }
}
