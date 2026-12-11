import SwiftUI

/// Pairing with a desktop or organization: the camera window the orb is read
/// through, the reticle and stage visuals, and the motion between steps.
public enum PairingStyle {
  /// The square camera window, sized for an orb held at arm's length.
  public static let window: CGFloat = 280
  public static let windowRadius: CGFloat = 28
  public static let windowRim: CGFloat = 1
  /// The orb alignment ring inside the camera window.
  public static let reticleDiameter: CGFloat = 164
  public static let reticleStroke: CGFloat = 1.75
  public static let reticleSpottedStroke: CGFloat = 2.5
  public static let reticleCornerInset: CGFloat = 22
  public static let reticleCornerLength: CGFloat = 18
  public static let reticleCornerRadius: CGFloat = 8
  public static let reticleSpottedScale: CGFloat = 0.94
  public static let reticleIdleOpacity: Double = 0.48
  public static let reticleSpottedOpacity: Double = 0.95
  /// A subtle dark scrim around the reticle edges so the orb stands out.
  public static let reticleScrimOpacity: Double = 0.24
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
  /// The code field, wide enough for `ABCD-2345` at the title size.
  public static let codeFont = Font.system(size: 24, weight: .semibold, design: .monospaced)
  /// A key's short fingerprint (`F98D 04C0 7851 5FD8`), to compare with the
  /// one the Mac shows: monospaced so the groups line up as they do there.
  public static let fingerprintFont = Font.system(size: 20, weight: .semibold, design: .monospaced)
  /// Status badge pulse timing and sizing.
  public static let statusPulsePeriod: TimeInterval = 1.6
  public static let statusPulseMinOpacity: Double = 0.35
}
