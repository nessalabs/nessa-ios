import Foundation

/// Where Apple finds this phone.
public struct AlertAddress: Equatable, Sendable {
  /// Apple reaches an app from the App Store or TestFlight by one way, and one Xcode installed
  /// by another.
  public enum Environment: String, Sendable { case development, production }
  /// Apple's name for the app on this phone, in lowercase hex.
  public let token: String
  public let environment: Environment
  public init(token: Data, environment: Environment) {
    self.token = token.map { String(format: "%02x", $0) }.joined()
    self.environment = environment
  }
}

/// What a computer sends this phone through Apple while the phone isn't connected to it.
public enum AlertWish: Equatable, Sendable {
  case nothing
  case alerts(at: AlertAddress, about: Set<WorkAlert.Kind>)
}

/// `phoneAlerts.*`: what this phone wants to hear of a computer.
public protocol PhoneAlertsGateway: Sendable {
  func tell(_ wish: AlertWish) async throws
}

/// An alert that came through Apple. It names what it is about and says nothing of it.
public struct RemoteAlert: Equatable, Sendable {
  /// The id the phone's own alert about the same thing has.
  public let id: String
  public let kind: WorkAlert.Kind
  public let tap: AlertTap
  /// `named` is what the alert carries beside Apple's part.
  public init?(_ named: [String: Any]) {
    guard let computer = named["computer"] as? String, let gateway = GatewayID(rawValue: computer),
      let thing = named["thing"] as? String
    else { return nil }
    let chat = named["chat"] as? String
    var handoff: String?
    switch named["kind"] as? String {
    case "needs_you": (kind, id) = (.needsYou, WorkAlert.reviewPrefix(at: gateway) + thing)
    case "finished": (kind, id) = (.finished, WorkAlert.endedID(thing, at: gateway))
    case "failed": (kind, id) = (.failed, WorkAlert.endedID(thing, at: gateway))
    case "handoff":
      (kind, id) = (.handoff, WorkAlert.handoffID(thing, at: gateway))
      handoff = thing
    default: return nil
    }
    tap = AlertTap(gateway: computer, chat: chat, handoff: handoff)
  }
}
