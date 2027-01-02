import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// A sideways drag that moves what it starts on. Once it is one, the touch is its alone: nothing
/// under the finger is pressed when it is let go, which a SwiftUI drag running beside the content
/// can't promise.
///
/// Distances and speeds are positive away from the leading edge.
struct NessaSideDrag: ViewModifier {
  enum Start {
    /// From anywhere, either way.
    case anywhere
    /// At most this far in from the leading edge, and only away from it.
    case edge(CGFloat)
    /// From what has no use for a sideways drag itself, clear of the system's own at the leading
    /// edge, and only toward where it is `wanted`.
    case content(wanted: (_ toward: CGFloat) -> Bool)
  }

  let isEnabled: Bool
  let start: Start
  let onMove: (CGFloat) -> Void
  let onEnd: (_ travel: CGFloat, _ velocity: CGFloat) -> Void
  /// The system took the touch.
  let onCancel: () -> Void

  func body(content: Content) -> some View {
    #if os(iOS)
      content.gesture(NessaSidePan(drag: self))
    #else
      content
    #endif
  }
}

#if os(iOS)
  private struct NessaSidePan: UIGestureRecognizerRepresentable {
    let drag: NessaSideDrag

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
      Coordinator(start: drag.start)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
      let pan = UIPanGestureRecognizer()
      pan.maximumNumberOfTouches = 1
      pan.delegate = context.coordinator
      return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
      context.coordinator.start = drag.start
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
      var start: NessaSideDrag.Start

      init(start: NessaSideDrag.Start) { self.start = start }

      func gestureRecognizer(
        _ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch
      ) -> Bool {
        if case .anywhere = start { return true }
        guard let pan = recognizer as? UIPanGestureRecognizer, let window = touch.window else {
          return false
        }
        let x = touch.location(in: window).x
        let inset = NessaSidePan.sign(of: pan) > 0 ? x : window.bounds.width - x
        return switch start {
        case .anywhere: true
        case .edge(let reach): inset <= reach
        case .content:
          inset > NessaPageSwipeStyle.systemEdge
            && !Self.usesSideDrags(touch.view, below: pan.view)
        }
      }

      /// Only a sideways drag; anything else is the content's. Told by its speed, since a slow
      /// one has no distance yet when this is asked.
      func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
        let speed = pan.velocity(in: pan.view)
        let away = speed.x * NessaSidePan.sign(of: pan)
        return switch start {
        case .anywhere: abs(away) > abs(speed.y)
        case .edge: away > abs(speed.y)
        case .content(let wanted): abs(away) > abs(speed.y) && wanted(away)
        }
      }

      /// Whether something from the touched view up to `top` scrolls sideways, follows a drag of
      /// its own, or has words being written or chosen.
      private static func usesSideDrags(_ touched: UIView?, below top: UIView?) -> Bool {
        var next = touched
        while let view = next, view !== top {
          if let text = view as? UITextView, text.isEditable || text.selectedRange.length > 0 {
            return true
          }
          if view is UITextField { return true }
          if let scroll = view as? UIScrollView, scroll.isScrollEnabled {
            let insets = scroll.adjustedContentInset
            if scroll.contentSize.width + insets.left + insets.right > scroll.bounds.width + 1 {
              return true
            }
          }
          // Exactly a pan: scrolling and the system's own ways back are subclasses of it.
          if view.gestureRecognizers?.contains(where: {
            $0.isEnabled && type(of: $0) == UIPanGestureRecognizer.self
          }) == true {
            return true
          }
          next = view.superview
        }
        return false
      }

      /// A list or row of filters under the finger scrolls once this turns out to be no such drag.
      func gestureRecognizer(
        _ recognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy other: UIGestureRecognizer
      ) -> Bool {
        if other is UIPanGestureRecognizer { return true }
        guard case .content = start, #available(iOS 26, *) else { return false }
        // The system's swipe back from anywhere on the page.
        let stack = sequence(first: recognizer.view as UIResponder?) { $0?.next }
          .lazy.compactMap { $0 as? UINavigationController }.first
        return other === stack?.interactiveContentPopGestureRecognizer
      }
    }
  }
#endif
