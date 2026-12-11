import Foundation
import Observation

/// Signing in to the person's Nessa account and finding their Macs, so this
/// phone can connect without a code. Connecting hands the chosen Mac to the
/// desktop pairing (`DesktopLinkViewModel.introduce`), which waits for the
/// owner's approval exactly as a code pairing does. Signing in or out never
/// pairs or unpairs a Mac.
@Observable
@MainActor public final class NessaCloudViewModel {
  public enum Phase: Equatable {
    /// Not signed in, or the person closed the sign-in sheet.
    case signedOut
    case signingIn
    case findingMacs
    /// The Macs the account lists. With exactly one, connecting starts on its own.
    case macs([CloudMac])
    case failed(NessaCloudFailure)
  }
  public private(set) var phase: Phase = .signedOut
  /// The account this phone is signed in to, once read or signed in.
  public private(set) var account: CloudAccount?
  /// The Macs the account listed last, for Settings' Devices page.
  public private(set) var listedMacs: [CloudMac] = []
  private let cloud: (any NessaCloudAccountPort)?
  private let link: DesktopLinkViewModel
  private let deviceName: String
  /// Each sign-in or listing; a newer one, or `reset`, makes an older answer land nowhere.
  @ObservationIgnored private var generation = 0

  public init(
    cloud: (any NessaCloudAccountPort)?, link: DesktopLinkViewModel, deviceName: String
  ) {
    self.cloud = cloud
    self.link = link
    self.deviceName = deviceName
  }

  /// Whether this build can sign in to Nessa and connect through it.
  public var available: Bool { cloud != nil && link.available }
  /// Whether this build has a Nessa account to show at all, connecting or not.
  public var accountAvailable: Bool { cloud != nil }
  public var busy: Bool { phase == .signingIn || phase == .findingMacs }
  /// Signed in with a sign-in that has not run out.
  public var signedIn: Bool { account.map { !$0.expired } ?? false }

  public func load() async {
    guard let cloud else { return }
    account = try? await cloud.account()
  }

  /// Where the Nessa way of pairing begins: the Macs when signed in, else the
  /// sign-in button.
  public func start() {
    if signedIn { return findMacs() }
    reset()
    // No account read yet (launch still reading it, or the Keychain was locked
    // then): read it now, and list the Macs if one is kept.
    guard account == nil, let cloud else { return }
    let mine = generation
    Task {
      guard let kept = try? await cloud.account(), mine == generation else { return }
      account = kept
      if phase == .signedOut, signedIn { findMacs() }
    }
  }

  /// Signs in, then lists the Macs unless `findingMacs` is false (Settings
  /// signs in without pairing: a phone already paired keeps its Mac).
  public func signIn(findingMacs: Bool = true) {
    guard let cloud, !busy else { return }
    let mine = advance(to: .signingIn)
    Task {
      do {
        let account = try await cloud.signIn(deviceName: deviceName)
        // Kept even when superseded: the account is signed in on this phone.
        self.account = account
        guard mine == generation else { return }
        guard findingMacs else { return phase = .signedOut }
        await listMacs(cloud, mine)
      } catch NessaCloudFailure.notFinished {
        guard mine == generation else { return }
        phase = .signedOut
      } catch {
        guard mine == generation else { return }
        phase = .failed(Self.failure(error))
      }
    }
  }

  public func findMacs() {
    guard let cloud, !busy else { return }
    let mine = advance(to: .findingMacs)
    Task { await listMacs(cloud, mine) }
  }

  private func listMacs(_ cloud: any NessaCloudAccountPort, _ mine: Int) async {
    phase = .findingMacs
    do {
      let macs = try await cloud.macs()
      listedMacs = macs
      guard mine == generation else { return }
      phase = .macs(macs)
      if macs.count == 1 { connect(macs[0]) }
    } catch {
      guard mine == generation else { return }
      phase = .failed(Self.failure(error))
    }
  }

  /// Introduce this phone to `mac`; the owner approves it there.
  public func connect(_ mac: CloudMac) {
    guard let cloud, case .macs = phase else { return }
    link.introduce(mac, deviceName: deviceName, through: cloud)
  }

  /// Reads the Macs the account lists again, for Settings, without moving the
  /// pairing's steps; a failed read keeps the last list.
  public func refreshMacs() async {
    guard let cloud, signedIn else { return }
    if let macs = try? await cloud.macs() { listedMacs = macs }
  }

  /// Connect to `mac`, picked from Settings rather than from the pairing
  /// sheet's list: it is added alongside existing approved Macs once its owner
  /// approves.
  public func connect(chosen mac: CloudMac) {
    guard cloud != nil, available else { return }
    if !link.busy(for: mac.id) {
      link.reset(for: mac.id)
    }
    advance(to: .macs(listedMacs.contains(mac) ? listedMacs : [mac]))
    connect(mac)
  }

  /// After a pairing through the account stopped: sign in again when the
  /// sign-in ended, else list the Macs again (connecting again with one).
  public func recover(from failure: DesktopLinkFailure) {
    if let target = link.activeTargetID {
      link.reset(for: target)
    } else {
      link.reset()
    }
    if failure == .signedOut {
      reset()
      signIn()
    } else {
      findMacs()
    }
  }

  /// Whether moving on from `failure`, a sign-in or listing that stopped,
  /// means signing in again: the sign-in ended, or none succeeded.
  public func signsInAgain(after failure: NessaCloudFailure) -> Bool {
    failure == .signedOut || !signedIn
  }

  /// After a sign-in or listing stopped: sign in again when there is no live
  /// sign-in, else list the Macs again.
  public func retry(after failure: NessaCloudFailure) {
    if signsInAgain(after: failure) {
      reset()
      signIn()
    } else {
      findMacs()
    }
  }

  /// Signs out, and shows the account as it really is afterwards: kept when
  /// it could not be forgotten. A paired Mac stays paired.
  public func signOut() async {
    reset()
    guard let cloud else { return }
    do {
      try await cloud.signOut()
      account = nil
      listedMacs = []
    } catch {
      account = try? await cloud.account()
    }
  }

  public func reset() {
    generation += 1
    phase = .signedOut
  }

  @discardableResult private func advance(to next: Phase) -> Int {
    generation += 1
    phase = next
    return generation
  }

  static func failure(_ error: any Error) -> NessaCloudFailure {
    (error as? NessaCloudFailure) ?? .other
  }

  /// What a failure says to the person.
  public static func sentence(_ failure: NessaCloudFailure) -> String {
    switch failure {
    case .signedOut: return "Your Nessa sign-in has ended. Sign in again to find your Macs."
    case .unreachable: return "Couldn't reach Nessa right now. Try again in a moment."
    case .refused: return "Nessa didn't accept this sign-in. Try again."
    case .storage: return "This phone couldn't keep your Nessa sign-in."
    case .notFinished, .other: return "Something went wrong signing in. Try again."
    }
  }
}
