import Foundation

/// Why a Nessa Cloud call did not happen, in the terms the phone can say.
public enum NessaCloudFailure: Error, Equatable, Sendable {
  /// The person closed the sign-in sheet, or a sign-out replaced the sign-in.
  case notFinished
  /// No account is kept, or its sign-in ran out: sign in again.
  case signedOut
  /// The directory did not answer, cannot answer now, or asked the phone to wait.
  case unreachable
  /// The person declined, or the directory turned this phone away.
  case refused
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

/// The phone's Nessa account: signing in, the Macs it lists, and introducing
/// this phone to one of them. Every call may block on the network or the
/// person; none runs on the main actor. Signing in or out never pairs or
/// unpairs a Mac.
public protocol NessaCloudAccountPort: Sendable {
  /// The kept account, or nil. Reads only this phone.
  func account() async throws -> CloudAccount?
  /// Sign in through the system's sign-in sheet and list this phone as
  /// `deviceName`. Throws `NessaCloudFailure.notFinished` when the person
  /// closes the sheet.
  func signIn(deviceName: String) async throws -> CloudAccount
  /// Remove this phone from the directory as far as it answers, then forget
  /// the account.
  func signOut() async throws
  /// The Macs the account lists, each verified.
  func macs() async throws -> [CloudMac]
  /// Introduce this phone to `mac` on `session`, a session opened on the
  /// directory pairing will keep. The owner then approves at the Mac and
  /// `session.status()` follows it as for a code.
  func introduce(_ mac: CloudMac, deviceName: String, on session: any RetainedSession)
    async throws -> CloudIntroduction
}
