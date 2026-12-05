import Foundation

/// Signing in to an organization's hosted gateway, for the sign-in sheet
/// and the screens that show which organization this phone is in.
@MainActor public final class OrganizationSignInViewModel: ObservableObject {
  public enum Phase: Equatable {
    case idle
    case signingIn
    case signedIn(HostedOrganization)
    case failed(String)
  }
  @Published public private(set) var phase: Phase = .idle
  /// The organization this phone is signed in to, once read or signed in.
  @Published public private(set) var organization: HostedOrganization?
  private let signIn: OrganizationSignIn?
  private var attempt = 0

  public init(signIn: OrganizationSignIn?) { self.signIn = signIn }

  /// Whether this build can sign in to an organization at all.
  public var available: Bool { signIn != nil }
  public var busy: Bool { phase == .signingIn }

  public func load() async {
    organization = try? await signIn?.current()
  }
  /// Sign in at `typed`. A newer attempt, or `reset`, makes this one's
  /// answer land nowhere.
  public func submit(_ typed: String) {
    guard let signIn, !busy else { return }
    attempt += 1
    let mine = attempt
    phase = .signingIn
    Task {
      do {
        let organization = try await signIn.signIn(typed)
        guard mine == attempt else { return }
        self.organization = organization
        phase = .signedIn(organization)
      } catch {
        guard mine == attempt else { return }
        phase = .failed(Self.sentence(error))
      }
    }
  }
  /// Signs out, and shows the organization as it really is afterwards: kept
  /// when the sign-in could not be removed.
  public func signOut() async {
    reset()
    guard let signIn else {
      organization = nil
      return
    }
    do {
      try await signIn.signOut()
      organization = nil
    } catch {
      do { organization = try await signIn.current() } catch {}
    }
  }
  public func reset() {
    attempt += 1
    phase = .idle
  }

  static func sentence(_ error: any Error) -> String {
    (error as? OrganizationSignInFailure)?.errorDescription
      ?? OrganizationSignInFailure.other.errorDescription ?? ""
  }
}
