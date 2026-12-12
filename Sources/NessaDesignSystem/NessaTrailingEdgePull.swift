import SwiftUI

/// Measures and rubber-band math for pulling a destination in from the trailing
/// side of a screen.
public enum NessaEdgePullStyle {
  /// Share of the screen width from the trailing edge where a leftward pull may begin,
  /// leaving the leading side free for system back navigation.
  public static let edgeGrabFraction: CGFloat = 0.65
  /// Minimum trailing-edge grab width on narrow layouts, in points.
  public static let edgeGrab: CGFloat = 96
  /// Raw leftward pull distance required to arm and trigger the action.
  public static let threshold: CGFloat = 64
  /// Predicted end translation that counts as a deliberate flick.
  public static let flickDistance: CGFloat = 104
  /// Maximum visual travel under rubber-band resistance.
  public static let maxOffset: CGFloat = 52
  /// Resistance curve constant; lower feels heavier.
  public static let damping: CGFloat = 0.52
  /// Size of the peeking glass glyph badge.
  public static let badgeSize: CGFloat = 40
  public static let badgeInset: CGFloat = NessaSpacing.md
  public static let badgeSlideIn: CGFloat = 24
  public static let releaseMotion = Animation.spring(duration: 0.28, bounce: 0.06)

  /// Logarithmic rubber-band displacement for a positive `pull` distance.
  public static func dampedOffset(for pull: CGFloat) -> CGFloat {
    guard pull > 0 else { return 0 }
    return maxOffset * (1 - exp(-pull / (maxOffset / damping)))
  }

  /// Normalized progress (0...1) toward arming the pull action.
  public static func progress(for pull: CGFloat) -> CGFloat {
    guard pull > 0 else { return 0 }
    return min(1, pull / threshold)
  }

  /// Whether a drag starting at `startX` in a view of `width` with translation
  /// `(dx, dy)` qualifies as a trailing leftward pull.
  public static func isTrailingPull(
    startX: CGFloat, width: CGFloat, dx: CGFloat, dy: CGFloat
  ) -> Bool {
    guard width > 0 else { return false }
    let grab = max(edgeGrab, width * edgeGrabFraction)
    guard startX >= width - grab else { return false }
    guard dx < 0 else { return false }
    return abs(dx) > abs(dy) * 1.4
  }
}

/// Lets the person pull from the trailing edge with subtle rubber-band
/// resistance and a peeking glass icon to open a secondary view (such as a
/// project's Threads / Tasks / Artifacts hub) without tapping the top bar.
private struct NessaTrailingEdgePull: ViewModifier {
  let icon: NessaIconName
  let enabled: Bool
  let action: () -> Void

  @State private var width: CGFloat = 0
  @State private var rawPull: CGFloat = 0
  @State private var armed = false
  @State private var tracking = false
  @State private var triggered = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    let progress = NessaEdgePullStyle.progress(for: rawPull)
    let offset = reduceMotion ? 0 : NessaEdgePullStyle.dampedOffset(for: rawPull)

    content
      .offset(x: -offset)
      .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
      .overlay(alignment: .trailing) {
        if rawPull > 1 && !triggered {
          NessaIcon(icon, size: MessagesStyle.rowIcon)
            .foregroundStyle(armed ? NessaColor.foreground : NessaColor.mutedForeground)
            .frame(width: NessaEdgePullStyle.badgeSize, height: NessaEdgePullStyle.badgeSize)
            .messagesGlass()
            .scaleEffect(0.82 + 0.18 * progress)
            .offset(x: reduceMotion ? 0 : (1 - progress) * NessaEdgePullStyle.badgeSlideIn)
            .opacity(Double(min(1, progress * 1.4)))
            .padding(.trailing, NessaEdgePullStyle.badgeInset)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
      }
      .simultaneousGesture(
        DragGesture(minimumDistance: 12, coordinateSpace: .local)
          .onChanged { value in
            guard enabled, !triggered else { return }
            if !tracking {
              guard NessaEdgePullStyle.isTrailingPull(
                startX: value.startLocation.x, width: width,
                dx: value.translation.width, dy: value.translation.height
              ) else { return }
              tracking = true
            }
            let pull = max(0, -value.translation.width)
            rawPull = pull
            let nowArmed = pull >= NessaEdgePullStyle.threshold
            if nowArmed != armed { armed = nowArmed }
          }
          .onEnded { value in
            guard tracking else { return }
            let pull = max(0, -value.translation.width)
            let predicted = max(0, -value.predictedEndTranslation.width)
            let shouldTrigger =
              pull >= NessaEdgePullStyle.threshold
              || (pull >= NessaEdgePullStyle.threshold * 0.45
                && predicted >= NessaEdgePullStyle.flickDistance)
            tracking = false
            armed = false
            if shouldTrigger {
              // Hold the pulled offset while the push transition starts so the view doesn't
              // snap rightward against NavigationStack's leftward slide.
              triggered = true
              action()
            } else {
              withAnimation(reduceMotion ? nil : NessaEdgePullStyle.releaseMotion) {
                rawPull = 0
              }
            }
          }
      )
      .onDisappear {
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) {
          rawPull = 0
          tracking = false
          armed = false
          triggered = false
        }
      }
      .task(id: triggered) {
        guard triggered else { return }
        // Safety reset if the action didn't navigate away.
        try? await Task.sleep(for: .milliseconds(450))
        guard triggered else { return }
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) {
          rawPull = 0
          triggered = false
        }
      }
      .sensoryFeedback(.impact(weight: .light), trigger: armed) { _, nowArmed in nowArmed }
  }
}

extension View {
  /// Adds a trailing-edge rubber-band pull gesture that peeks `icon` and runs
  /// `action` once pulled past the resistance detent.
  public func nessaTrailingEdgePull(
    icon: NessaIconName, enabled: Bool = true, action: @escaping () -> Void
  ) -> some View {
    modifier(NessaTrailingEdgePull(icon: icon, enabled: enabled, action: action))
  }
}
