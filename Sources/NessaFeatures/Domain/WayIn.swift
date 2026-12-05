import Foundation

/// The route the phone's session takes, decided from what the phone keeps,
/// in one order wherever it is decided: at launch, after a sign-in or a
/// pairing, and after either ends. The organization signed in to comes
/// first, then the paired Mac, then the address saved last.
public enum WayIn: Equatable, Sendable {
  case organization(HostedOrganization)
  case desktop(LinkedDesktop)
  case saved

  public static func of(organization: HostedOrganization?, desktop: LinkedDesktop?) -> WayIn {
    if let organization { return .organization(organization) }
    if let desktop { return .desktop(desktop) }
    return .saved
  }
}
