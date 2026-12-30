import Foundation
import Observation

/// The person's Nessa account on this phone: signing in and out, the one list
/// of their devices, and finding a Mac on it to connect to without a code.
/// Connecting hands the chosen Mac to the desktop pairing
/// (`DesktopLinkViewModel.introduce`), which waits for the owner's approval
/// exactly as a code pairing does. Signing in or out never pairs or unpairs a
/// Mac.
///
/// Who is signed in is only ever what the phone last kept: every step reads
/// it again (`readAccount`) instead of concluding it from the step's answer.
@Observable
@MainActor public final class NessaCloudViewModel {
  public enum Phase: Equatable {
    /// Nothing is going on: not signing in and not listing.
    case signedOut
    case signingIn
    case findingMacs
    /// The Macs the account lists. With exactly one, connecting starts on its own.
    case macs([CloudMac])
    case failed(NessaCloudFailure)
  }
  /// What the person asked of the account that did not happen.
  public enum Problem: Equatable {
    case signOut
    case remove(NessaCloudFailure)
  }
  public private(set) var phase: Phase = .signedOut
  /// The account this phone is signed in to, once read. Its name and email
  /// arrive later, when Nessa Cloud answers.
  public private(set) var account: CloudAccount?
  /// This phone was signed out from elsewhere, until it signs in again.
  public private(set) var endedElsewhere = false
  /// Why nobody is signed in, when that isn't what the person asked for.
  var signInTrouble: String? {
    if let problem { return Self.sentence(problem) }
    if case .failed(let failure) = phase { return Self.sentence(failure) }
    return endedElsewhere ? Self.endedElsewhereSentence : nil
  }
  /// The devices the person is signed in on, as listed last.
  public private(set) var devices: [CloudDevice] = []
  /// Why the devices could not be read last, until they are.
  public private(set) var listingFailure: NessaCloudFailure?
  /// The devices being removed now.
  public private(set) var removing: Set<CloudDevice.ID> = []
  public private(set) var problem: Problem?
  /// The listed computers this phone can reach, the one used last first.
  public private(set) var listedMacs: [CloudMac] = []
  private let cloud: (any NessaCloudAccountPort)?
  private let link: DesktopLinkViewModel
  private let deviceName: String
  /// Each sign-in or listing; a newer one, or `reset`, makes an older answer land nowhere.
  @ObservationIgnored private var generation = 0
  /// Each reading of who is signed in; only the one begun last lands.
  @ObservationIgnored private var accountReads = 0
  /// Each reading of the devices.
  @ObservationIgnored private var deviceReads = 0
  /// The last of those that is shown, or that a change since made out of
  /// date; only a reading begun after it lands.
  @ObservationIgnored private var devicesLanded = 0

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
  public var signedIn: Bool { account != nil }
  /// The listed computers that did not say yet where they are reached.
  public var unreadyComputers: [CloudDevice] {
    devices.filter { $0.kind == .computer && $0.reach == nil }
  }

  /// Reads who is signed in, from this phone alone.
  public func load() async {
    guard let cloud else { return }
    try? await readAccount(cloud)
  }

  /// Reads who is signed in, then asks Nessa Cloud whose account it is and for
  /// the devices, without moving the pairing's steps. What it does not answer
  /// stays as it was, with the reason in `listingFailure`. This is also how
  /// the phone learns that it was signed out from elsewhere.
  public func refresh() async {
    guard let cloud else { return }
    try? await readAccount(cloud)
    guard signedIn else { return }
    _ = try? await readDevices(cloud)
    await readPerson(cloud)
  }

  /// Where the Nessa way of pairing begins: the Macs when signed in, else the
  /// sign-in button.
  public func start() {
    if signedIn { return findMacs() }
    reset()
    // No account read yet (launch still reading it, or the Keychain was locked
    // then): read it now, and list the Macs if one is kept.
    guard let cloud else { return }
    let mine = generation
    Task {
      try? await readAccount(cloud)
      guard mine == generation, phase == .signedOut, signedIn else { return }
      findMacs()
    }
  }

  /// Signs in, then lists the Macs to connect to unless `findingMacs` is false
  /// (Settings signs in without pairing: a phone already paired keeps its Mac).
  public func signIn(findingMacs: Bool = true) {
    guard let cloud, !busy else { return }
    let mine = advance(to: .signingIn)
    problem = nil
    Task {
      var stopped: NessaCloudFailure?
      do { try await cloud.signIn(deviceName: deviceName) } catch { stopped = Self.failure(error) }
      // Read even when superseded: this phone may be signed in all the same.
      do { try await readAccount(cloud) } catch { stopped = stopped ?? Self.failure(error) }
      guard mine == generation else { return }
      if let stopped {
        phase = stopped == .notFinished ? .signedOut : .failed(stopped)
      } else if findingMacs {
        await listMacs(cloud, mine)
        await readPerson(cloud)
      } else {
        phase = .signedOut
        await refresh()
      }
    }
  }

  public func findMacs() {
    guard let cloud, !busy else { return }
    let mine = advance(to: .findingMacs)
    Task {
      await listMacs(cloud, mine)
      if let account, !account.isNamed { await readPerson(cloud) }
    }
  }

  private func listMacs(_ cloud: any NessaCloudAccountPort, _ mine: Int) async {
    phase = .findingMacs
    do {
      let macs = CloudDevice.macs(in: try await readDevices(cloud))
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
    failure == .signedOut || failure == .endedElsewhere || !signedIn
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

  /// Signs `device` out of the account from this phone. A Mac this phone is
  /// paired with stays paired. Signing this phone out is `signOut`.
  public func remove(_ device: CloudDevice) async {
    guard let cloud, !device.isThisPhone, !removing.contains(device.id) else { return }
    removing.insert(device.id)
    problem = nil
    defer { removing.remove(device.id) }
    do {
      try await cloud.remove(device)
      show(devices.filter { $0.id != device.id })
      // The same device may have signed in again meanwhile: show that.
      _ = try? await readDevices(cloud)
    } catch {
      await settle(error, cloud)
      if signedIn { problem = .remove(Self.failure(error)) }
    }
  }

  /// The person has seen, or left, what did not happen.
  public func clearProblem() { problem = nil }

  /// Signs out, and shows the account as it really is afterwards: kept when
  /// the phone could not save that. A paired Mac stays paired. After
  /// `endedElsewhere` it says the person has read that.
  public func signOut() async {
    reset()
    guard let cloud else { return }
    problem = nil
    do {
      try await cloud.signOut()
      try await readAccount(cloud)
    } catch {
      try? await readAccount(cloud)
      if signedIn || endedElsewhere { problem = .signOut }
    }
  }

  // MARK: What the phone keeps and Nessa Cloud lists

  /// Shows who is signed in as this phone keeps it now. A reading that began
  /// before this one lands nowhere, so the last one, begun after every step
  /// that changed it, decides.
  private func readAccount(_ cloud: any NessaCloudAccountPort) async throws {
    accountReads += 1
    let mine = accountReads
    let now = try await cloud.current()
    guard mine == accountReads else { return }
    endedElsewhere = now == .endedElsewhere
    guard case .signedIn(let id) = now else {
      account = nil
      problem = nil
      return show([])
    }
    guard account?.id != id else { return }
    account = CloudAccount(id: id)
    show([])
  }

  /// Shows the devices Nessa Cloud lists for the account shown, unless
  /// something newer is shown, and returns what is shown.
  private func readDevices(_ cloud: any NessaCloudAccountPort) async throws -> [CloudDevice] {
    deviceReads += 1
    let mine = deviceReads
    do {
      let read = try await cloud.devices()
      if mine > devicesLanded, read.accountID == account?.id {
        show(read.devices, landing: mine)
      }
      return devices
    } catch {
      await settle(error, cloud)
      if mine == deviceReads, mine > devicesLanded, signedIn { listingFailure = Self.failure(error) }
      throw error
    }
  }

  /// Shows whose account this is, when it is still that account.
  private func readPerson(_ cloud: any NessaCloudAccountPort) async {
    do {
      let read = try await cloud.person()
      if read.id == account?.id { account = read }
    } catch {
      await settle(error, cloud)
    }
  }

  /// A refused sign-in is read from the phone, which knows what it means now.
  private func settle(_ error: any Error, _ cloud: any NessaCloudAccountPort) async {
    switch Self.failure(error) {
    case .signedOut, .endedElsewhere: try? await readAccount(cloud)
    default: break
    }
  }

  /// Shows `list`, the answer of the reading `landing`, or a change after
  /// which no reading begun so far counts. An earlier reading lands nowhere.
  private func show(_ list: [CloudDevice], landing read: Int? = nil) {
    devicesLanded = read ?? deviceReads
    listingFailure = nil
    devices = list
    listedMacs = CloudDevice.macs(in: list)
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
    case .endedElsewhere: return endedElsewhereSentence
    case .tooLate: return "Signing in took too long. Try again."
    case .unreachable: return "Couldn't reach Nessa right now. Try again in a moment."
    case .refused: return "Nessa didn't accept this sign-in. Try again."
    case .clockOff:
      return "This phone's clock is wrong. Set its date and time to automatic, then try again."
    case .storage: return "This phone couldn't keep your Nessa sign-in."
    case .notFinished, .other: return "Something went wrong signing in. Try again."
    }
  }

  /// Why nobody is signed in on this phone any more, when the phone did not do it.
  public static let endedElsewhereSentence =
    "This phone was signed out of Nessa. It was removed on another device, or not used for 90 days."

  /// Why the list of devices is missing or old.
  public static func listingSentence(_ failure: NessaCloudFailure) -> String {
    switch failure {
    case .unreachable, .clockOff: return sentence(failure)
    default: return "Your devices couldn't be read. Try again."
    }
  }

  /// What a problem says to the person.
  public static func sentence(_ problem: Problem) -> String {
    switch problem {
    case .signOut: return "This phone couldn't save that. Try again."
    case .remove(.unreachable): return sentence(NessaCloudFailure.unreachable)
    case .remove(.clockOff): return sentence(NessaCloudFailure.clockOff)
    case .remove: return "That device couldn't be removed. Try again."
    }
  }
}
