import SwiftUI

/// Pairing with a Mac or signing in to an organization: the stage visuals and the
/// motion between steps.
public enum PairingStyle {
  /// The hairline rim of a pairing surface.
  public static let windowRim: CGFloat = 1
  /// The visual stage card used while finding, enrolling, approving, or linked.
  public static let stageBadgeSize: CGFloat = 76
  public static let stageIconFont = Font.system(size: 30, weight: .medium)
  public static let stageSuccessIconFont = Font.system(size: 34, weight: .semibold)
  public static let stageCardPadding: CGFloat = 24
  public static let stageMinHeight: CGFloat = 248
  /// Step indicator dots at the top of a multi-step connection stage.
  public static let stepDotHeight: CGFloat = 5
  public static let stepDotInactiveWidth: CGFloat = 5
  public static let stepDotActiveWidth: CGFloat = 22
  public static let stepDotSpacing: CGFloat = 6
  /// A step changing (scanning, pairing, waiting, done): a short spring-eased fade.
  public static let stepAnimation = NessaMotion.standard(NessaMotion.normal)
  /// A key's short fingerprint (`F98D 04C0 7851 5FD8`), to compare with the
  /// one the Mac shows: monospaced so the groups line up as they do there.
  public static let fingerprintFont = Font.system(size: 20, weight: .semibold, design: .monospaced)
  /// Status badge pulse timing and sizing.
  public static let statusPulsePeriod: TimeInterval = 1.6
  public static let statusPulseMinOpacity: Double = 0.35
}
