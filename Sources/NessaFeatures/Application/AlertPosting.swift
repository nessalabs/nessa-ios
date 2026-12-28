import Foundation

public enum AlertPermission: Sendable { case undecided, allowed, denied }

/// What the person did with an alert: opened it, or gave one of its answers.
public struct AlertTap: Equatable, Sendable {
  /// The computer's id as the alert carried it.
  public let gateway: String
  public let chat: String?
  public let review: String?
  /// The invitation of an offered handoff.
  public let handoff: String?
  /// The chosen answer's id; nil for a plain tap.
  public let answer: String?
  public init(
    gateway: String, chat: String?, review: String? = nil, handoff: String? = nil,
    answer: String? = nil
  ) {
    self.gateway = gateway
    self.chat = chat
    self.review = review
    self.handoff = handoff
    self.answer = answer
  }
}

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
}

/// Keeps the app running a little longer once it left the screen.
@MainActor public protocol BackgroundHolding {
  func hold(_ work: @MainActor () async -> Void) async
}
