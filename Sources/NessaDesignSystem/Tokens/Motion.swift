import SwiftUI

/// nessa_ui's motion tokens (`--nessa-motion-*`) plus the springs the phone uses for touch.
///
/// Every duration sits in one band of the motion guide and stays under 300 ms:
/// micro-interactions 100–150 ms, standard UI 150–250 ms, sheets and drawers 200–300 ms,
/// page transitions 300–400 ms (left to the system's navigation). How often a motion is seen
/// decides its weight: what happens many times a day (a press, a sent message, a selection)
/// is short and nearly flat; only rare moments (a first empty inbox) get anything playful.
public enum NessaMotion {
  public static let normal: Double = 0.2
  public static let slow: Double = 0.3
  /// One revolution of an ambient effect such as the composer rim.
  public static let ambient: Double = 3.2

  /// `--nessa-motion-easing-standard`, cubic-bezier(0.2, 0, 0, 1).
  public static func standard(_ duration: Double = normal) -> Animation {
    .timingCurve(0.2, 0, 0, 1, duration: duration)
  }

  /// `--nessa-motion-easing-emphasized`, cubic-bezier(0.4, 0, 0.2, 1).
  public static func emphasized(_ duration: Double = slow) -> Animation {
    .timingCurve(0.4, 0, 0.2, 1, duration: duration)
  }

  /// A finger going down and coming back up. A micro-interaction seen constantly, so short
  /// and barely springy.
  public static let press = Animation.spring(duration: 0.12, bounce: 0.15)
  /// Something arriving on screen: standard UI.
  public static let enter = Animation.spring(duration: 0.25, bounce: 0.1)
  /// Something changing shape or swapping in place: standard UI.
  public static let morph = Animation.spring(duration: 0.22, bounce: 0.12)
  /// One question of a run giving way to the next: standard UI, flat.
  public static let step = Animation.spring(duration: 0.3, bounce: 0)
  /// The next one drifts in from the side it comes from while the last one fades the other way.
  public static var stepOn: AnyTransition {
    .asymmetric(
      insertion: .offset(x: stepShift).combined(with: .opacity),
      removal: .offset(x: -stepShift).combined(with: .opacity))
  }
  private static let stepShift: CGFloat = 28
  /// How far a pressed control sinks.
  public static let pressScale: CGFloat = 0.94
  /// How far a disabled control dims.
  public static let disabledOpacity: Double = 0.45
  /// How far a pressed control dims.
  public static let pressOpacity: Double = 0.82
  /// `nessa-enter`: an entering element starts this much smaller.
  public static let enterScale: CGFloat = 0.96
}
