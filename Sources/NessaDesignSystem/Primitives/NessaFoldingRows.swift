import SwiftUI

/// Rows that fold away when they leave. A row SwiftUI removes gives up its height in one frame,
/// and a scroll view that ended with it jumps by as much; here its height closes with the motion,
/// so what stands around it moves along. The row keeps its own state until it is gone.
public struct NessaFoldingRows<Item: Identifiable, Row: View>: View {
  private let items: [Item]
  private let spacing: CGFloat
  private let arrival: AnyTransition
  private let row: (Item) -> Row
  /// The rows as last drawn, those that are folding among them.
  @State private var drawn: [Item]
  @State private var folded: Set<Item.ID> = []
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// - Parameters:
  ///   - spacing: The gap of the stack these rows stand in, which goes with them.
  ///   - arrival: How a new row comes in.
  public init(
    _ items: [Item], spacing: CGFloat, arrival: AnyTransition = .opacity,
    @ViewBuilder row: @escaping (Item) -> Row
  ) {
    self.items = items
    self.spacing = spacing
    self.arrival = arrival
    self.row = row
    _drawn = State(initialValue: items)
  }

  public var body: some View {
    ForEach(Self.merged(items, into: drawn)) { item in
      let isFolded = folded.contains(item.id)
      NessaFold(share: isFolded ? 0 : 1) {
        row(item)
      }
      .opacity(isFolded ? 0 : 1)
      .padding(.bottom, isFolded ? -spacing : 0)
      .allowsHitTesting(!isFolded)
      .accessibilityHidden(isFolded)
      .transition(.asymmetric(insertion: arrival, removal: .identity))
      // On each row, since no rows at all is no view to hang it on. The first to tell does it.
      .onChange(of: items.map(\.id), initial: true) { _, ids in keepUp(with: ids) }
    }
  }

  private func keepUp(with ids: [Item.ID]) {
    drawn = Self.merged(items, into: drawn)
    // One that came back opens again.
    let leaving = Set(drawn.map(\.id)).subtracting(ids)
    guard leaving != folded else { return }
    withAnimation(reduceMotion ? nil : NessaMotion.step) {
      folded = leaving
    } completion: {
      let gone = leaving.intersection(folded)
      drawn.removeAll { gone.contains($0.id) }
      folded.subtract(gone)
    }
  }

  /// `items` in their order, with each drawn one that left kept after the one it followed.
  nonisolated static func merged(_ items: [Item], into drawn: [Item]) -> [Item] {
    let ids = Set(items.map(\.id))
    var rows = items
    for (index, item) in drawn.enumerated() where !ids.contains(item.id) {
      let place =
        index == 0 ? 0 : rows.firstIndex { $0.id == drawn[index - 1].id }.map { $0 + 1 }
      rows.insert(item, at: place ?? rows.endIndex)
    }
    return rows
  }
}

/// Its one child at a share of the child's height.
private struct NessaFold: Layout {
  var share: CGFloat
  var animatableData: CGFloat {
    get { share }
    set { share = newValue }
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let size = subviews.first?.sizeThatFits(proposal) ?? .zero
    return CGSize(width: size.width, height: size.height * max(share, 0))
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    subviews.first?.place(
      at: bounds.origin, proposal: ProposedViewSize(width: proposal.width, height: nil))
  }
}
