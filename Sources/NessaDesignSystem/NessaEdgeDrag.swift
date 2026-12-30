import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// A drag in from the leading edge. Once it is one, the touch is its alone: nothing it started
/// on is pressed when it is let go, which a SwiftUI drag running beside the content can't promise.
///
/// Distances and speeds are positive away from the edge.
struct NessaEdgeDrag: ViewModifier {
  let isEnabled: Bool
  /// How far in from the edge it may start.
  let reach: CGFloat
  let onMove: (CGFloat) -> Void
  let onEnd: (_ travel: CGFloat, _ velocity: CGFloat) -> Void
  /// The system took the touch.
  let onCancel: () -> Void

  func body(content: Content) -> some View {
    #if os(iOS)
      content.gesture(NessaEdgePan(drag: self))
    #else
      content
    #endif
  }
}

#if os(iOS)
  private struct NessaEdgePan: UIGestureRecognizerRepresentable {
    let drag: NessaEdgeDrag

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
      Coordinator(reach: drag.reach)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
      let pan = UIPanGestureRecognizer()
      pan.maximumNumberOfTouches = 1
      pan.delegate = context.coordinator
      return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
      context.coordinator.reach = drag.reach
      pan.isEnabled = drag.isEnabled
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
      let travel = pan.translation(in: pan.view).x * Self.sign(of: pan)
      switch pan.state {
      case .began, .changed: drag.onMove(travel)
      case .ended: drag.onEnd(travel, pan.velocity(in: pan.view).x * Self.sign(of: pan))
      case .cancelled, .failed: drag.onCancel()
      default: break
      }
    }

    static func sign(of pan: UIPanGestureRecognizer) -> CGFloat {
      pan.view?.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
      var reach: CGFloat

      init(reach: CGFloat) { self.reach = reach }

      func gestureRecognizer(
        _ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch
      ) -> Bool {
        guard let pan = recognizer as? UIPanGestureRecognizer, let window = touch.window else {
          return false
        }
        let x = touch.location(in: window).x
        return (NessaEdgePan.sign(of: pan) > 0 ? x : window.bounds.width - x) <= reach
      }

      /// Only a sideways drag away from the edge; anything else is the content's.
      func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
        let moved = pan.translation(in: pan.view)
        return moved.x * NessaEdgePan.sign(of: pan) > abs(moved.y)
      }

      /// A list or row of filters under the finger scrolls once this turns out to be no such drag.
      func gestureRecognizer(
        _ recognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy other: UIGestureRecognizer
      ) -> Bool { other is UIPanGestureRecognizer }
    }
  }
#endif
