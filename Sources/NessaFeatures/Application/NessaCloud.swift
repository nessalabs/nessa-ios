import Foundation

/// Why a Nessa Cloud call did not happen, in the terms the phone can say.
public enum NessaCloudFailure: Error, Equatable, Sendable {
  /// The person closed the sign-in sheet, or a sign-out or a later sign-in took over.
  case notFinished
  /// Nobody is signed in on this phone.
  case signedOut
  /// This phone was signed out from elsewhere (`CloudSignIn.endedElsewhere`).
  case endedElsewhere
  /// The sign-in page's answer came too late.
  case tooLate
  /// Nessa Cloud did not answer, cannot answer now, or asked the phone to wait.
  case unreachable
  /// The person declined, or Nessa Cloud turned the request away.
  case refused
  /// This phone's clock is wrong, so Nessa Cloud takes nothing it signs.
  case clockOff
  /// The Keychain could not keep or read the account.
  case storage
  /// Anything else; not for the person.
  case other
}

/// What introducing this phone to a Mac left: the pending enrollment, and the
/// short fingerprint of this phone's key for the person to compare at the Mac.
public struct CloudIntroduction: Equatable, Sendable {
  public let receipt: RetainedEnrollmentReceipt
  public let fingerprint: String?
  public init(receipt: RetainedEnrollmentReceipt, fingerprint: String?) {
    self.receipt = receipt
    self.fingerprint = fingerprint
  }
}

/// The phone's Nessa account: signing in and out, the one list of the
/// person's devices, and introducing this phone to a computer on it. Every
/// call may block on the network or the person; none runs on the main actor.
/// Signing in or out never pairs or unpairs a computer.
public protocol NessaCloudAccountPort: Sendable {
  /// Whether this phone is signed in. Reads only this phone.
  func current() async throws -> CloudSignIn
  /// Sign in through the system's sign-in sheet and list this phone as
  /// `deviceName`. Throws `NessaCloudFailure.notFinished` when the person
  /// closes the sheet. Read `current()` afterwards for who it was.
  func signIn(deviceName: String) async throws
  /// Sign out on this phone at once. Nessa Cloud hears it as soon as it can.
  func signOut() async throws
  /// The account this phone is signed in to, with the name and email Nessa
  /// Cloud knows now.
  func person() async throws -> CloudAccount
  /// The devices the person is signed in on, this phone among them.
  func devices() async throws -> CloudDeviceList
  /// Remove `device`, another device of the person, from the account.
  func remove(_ device: CloudDevice) async throws
  /// Introduce this phone to `mac` on `session`, a session opened on the
  /// directory pairing will keep. The owner then approves at the Mac and
  /// `session.status()` follows it as for a code.
  func introduce(_ mac: CloudMac, deviceName: String, on session: any RetainedSession)
    async throws -> CloudIntroduction
}
