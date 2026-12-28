import Foundation

public enum AlertPermission: Sendable { case undecided, allowed, denied }

/// The phone's own alerts: the Lock Screen, the banner and Notification Center.
@MainActor public protocol AlertPosting: AnyObject {
  func permission() async -> AlertPermission
  /// Asks the person once; later calls answer what they chose.
  func ask() async -> AlertPermission
  func post(_ alert: WorkAlert) async
  func withdraw(_ ids: [String])
  /// The alerts still to be seen.
  func standing() async -> [String]
  /// Takes every tap from now on, first the one that opened the app. The phone keeps the app
  /// awake until `take` returns.
  func onTap(_ take: @escaping @MainActor (AlertTap) async -> Void)
  /// Asks `seen` before an alert Apple brought is shown while the app is open: what the person
  /// is looking at needs no banner.
  func onArrival(_ seen: @escaping @MainActor (AlertTap) -> Bool)
  /// Asks Apple where it finds this phone. `take` hears it now, and again if it changes.
  func findAddress(_ take: @escaping @MainActor (AlertAddress) -> Void)
}

/// Keeps the app running a little longer once it left the screen.
@MainActor public protocol BackgroundHolding {
  func hold(_ work: @MainActor () async -> Void) async
}
