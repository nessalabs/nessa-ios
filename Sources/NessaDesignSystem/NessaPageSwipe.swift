import SwiftUI

/// Measures and decisions of turning to the page beside the one shown with a sideways swipe.
/// Distances and speeds are positive toward the trailing edge, which leads to the page before.
public enum NessaPageSwipeStyle {
  /// The system's swipe back from the edge keeps this much of it.
  public static let systemEdge: CGFloat = 28
  /// How far a slow drag has to go to turn the page.
  public static let threshold: CGFloat = 64
  /// How far and how fast a flick has to go.
  public static let flickDistance: CGFloat = 20
  public static let flickVelocity: CGFloat = 320
  /// How far the page itself gives way, and how heavy it feels; lower is heavier.
  static let maxOffset: CGFloat = 52
  static let damping: CGFloat = 0.52
  /// The sign of the page to come, which waits at its edge.
  static let sign: CGFloat = 40
  static let signSlideIn: CGFloat = 24
  /// How far to the side a page comes in from.
  static let entrance: CGFloat = 96
  static let motion = Animation.spring(duration: 0.28, bounce: 0.06)

  static func offset(for travel: CGFloat) -> CGFloat {
    let pull = maxOffset * (1 - exp(-abs(travel) / (maxOffset / damping)))
    return travel < 0 ? -pull : pull
  }

  /// Whether letting go here turns the page. A drag on its way back doesn't.
  public static func turns(travel: CGFloat, velocity: CGFloat) -> Bool {
    let along = travel < 0 ? -velocity : velocity
    if along < -flickVelocity { return false }
    return abs(travel) >= threshold || (abs(travel) >= flickDistance && along >= flickVelocity)
  }

  /// The place in a row of `count` a swipe toward `travel` leads to from `index`; the row ends at
  /// both ends.
  public static func neighbor(of index: Int, in count: Int, travel: CGFloat) -> Int? {
    let next = travel < 0 ? index + 1 : index - 1
    return travel != 0 && (0..<count).contains(next) ? next : nil
  }
}

/// The page on its way in. Pages that are screens of their own share one, so that the new screen
/// knows which side it comes from.
@MainActor @Observable public final class NessaPageTurn {
  fileprivate struct Arrival: Equatable {
    let page: AnyHashable
    let side: CGFloat
  }
  fileprivate var arrival: Arrival?

  public init() {}
}

private struct NessaPageSwipe<Page: Hashable>: ViewModifier {
  let pages: [NessaProjectTabs<Page>.Item]
  @Binding var selection: Page
  let turn: NessaPageTurn

  @State private var travel: CGFloat = 0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    let arrival = turn.arrival.flatMap { $0.page == AnyHashable(selection) ? $0 : nil }
    content
      .offset(x: reduceMotion ? 0 : arrival?.side ?? NessaPageSwipeStyle.offset(for: travel))
      .opacity(arrival == nil ? 1 : 0)
      .overlay(alignment: travel > 0 ? .leading : .trailing) { sign }
      .modifier(
        NessaSideDrag(
          isEnabled: pages.count > 1,
          start: .content { neighbor(toward: $0) != nil },
          onMove: { travel = neighbor(toward: $0) == nil ? 0 : $0 },
          onEnd: { land($0, velocity: $1) },
          onCancel: settle)
      )
      .sensoryFeedback(.impact(weight: .light), trigger: armed) { _, armed in armed }
      .onChange(of: arrival, initial: true) { _, arrival in
        guard arrival != nil else { return }
        travel = 0
        withAnimation(reduceMotion ? nil : NessaPageSwipeStyle.motion) { turn.arrival = nil }
      }
      .onDisappear { travel = 0 }
  }

  private var armed: Bool { abs(travel) >= NessaPageSwipeStyle.threshold }

  private func neighbor(toward travel: CGFloat) -> NessaProjectTabs<Page>.Item? {
    pages.firstIndex { $0.id == selection }
      .flatMap { NessaPageSwipeStyle.neighbor(of: $0, in: pages.count, travel: travel) }
      .map { pages[$0] }
  }

  @ViewBuilder private var sign: some View {
    if let page = neighbor(toward: travel) {
      let progress = min(1, abs(travel) / NessaPageSwipeStyle.threshold)
      let away = (1 - progress) * NessaPageSwipeStyle.signSlideIn
      NessaIcon(page.icon, size: MessagesStyle.rowIcon)
        .foregroundStyle(armed ? NessaColor.foreground : NessaColor.mutedForeground)
        .frame(width: NessaPageSwipeStyle.sign, height: NessaPageSwipeStyle.sign)
        .messagesGlass()
        .scaleEffect(0.82 + 0.18 * progress)
        .offset(x: reduceMotion ? 0 : travel > 0 ? -away : away)
        .opacity(min(1, progress * 1.4))
        .padding(.horizontal, NessaSpacing.md)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
  }

  private func land(_ travel: CGFloat, velocity: CGFloat) {
    guard NessaPageSwipeStyle.turns(travel: travel, velocity: velocity),
      let page = neighbor(toward: travel)
    else { return settle() }
    turn.arrival = .init(
      page: AnyHashable(page.id),
      side: travel > 0 ? -NessaPageSwipeStyle.entrance : NessaPageSwipeStyle.entrance)
    selection = page.id
  }

  private func settle() {
    withAnimation(reduceMotion ? nil : NessaPageSwipeStyle.motion) { travel = 0 }
  }
}

extension View {
  /// Swiping left or right turns to the page after or before the chosen one. What scrolls
  /// sideways under the finger keeps its swipe, and so does the system's way back at the edge.
  public func nessaPageSwipe<Page: Hashable>(
    _ pages: [NessaProjectTabs<Page>.Item], selection: Binding<Page>, turn: NessaPageTurn
  ) -> some View {
    modifier(NessaPageSwipe(pages: pages, selection: selection, turn: turn))
  }
}
