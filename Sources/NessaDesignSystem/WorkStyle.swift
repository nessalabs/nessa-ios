import SwiftUI

/// The measures every work screen shares (changes, files, GitHub, artifacts, terminals, the
/// browser, handoffs): plain gray grounds, no outlines, one row size, one button size.
public enum WorkStyle {
  public static let horizontal: CGFloat = NessaSpacing.md
  /// A row's text starts this far in, and its lit ground reaches the same distance out.
  public static let rowInset: CGFloat = 10
  public static let rowHeight: CGFloat = 56
  public static let rowGap: CGFloat = NessaSpacing.sm
  public static let rowRadius: CGFloat = NessaRadius.row
  public static let rowIcon: CGFloat = 20
  public static let rowTitle = Font.system(.subheadline, weight: .medium)
  public static let rowDetail = Font.system(.footnote)
  public static let group = Font.system(.footnote)
  public static let body = Font.system(.subheadline)
  public static let heading = Font.system(.title3, weight: .semibold)
  public static let ink = NessaColor.ink
  public static let quietInk = NessaColor.quietInk
  /// Ages, counts and group names.
  public static let faintInk = NessaColor.quietInk
  /// The row whose thing is open beside the list, on an opened Duo.
  public static let chosenFill = NessaColor.selected
  /// A card, a field or a message on the ground.
  public static let cardFill = NessaColor.surface
  public static let fieldFill = NessaColor.surface
  public static let cardRadius: CGFloat = NessaRadius.card
  public static let fieldRadius: CGFloat = NessaRadius.row
  public static let fieldHeight: CGFloat = NessaSpacing.minTapTarget
  public static let buttonHeight: CGFloat = 50
  public static let button = Font.system(.callout, weight: .semibold)
  public static let addedInk = NessaColor.added
  public static let removedInk = NessaColor.removed
  public static let addedFill = NessaColor.addedWash
  public static let removedFill = NessaColor.removedWash
  public static let chosenLineFill = NessaColor.accent.opacity(0.22)
  public static let tabHeight: CGFloat = NessaSpacing.minTapTarget
  public static let tabIcon: CGFloat = 21
  public static let tabGap: CGFloat = 14
  /// The row's own margin, past which nothing is hidden.
  public static let tabInset = horizontal - tabGap / 2
  public static let tabFade: CGFloat = 28
  public static let tabTitle = Font.system(.callout, weight: .semibold)
}

/// A project's pages as icons, only the open one with its name. It scrolls where the column is
/// narrower than the row, and keeps the open one in its middle, clear
/// of the faded edges.
public struct NessaIconTabs<ID: Hashable>: View {
  public struct Item: Identifiable {
    public let id: ID
    public let icon: NessaIconName
    public let title: String
    public init(id: ID, icon: NessaIconName, title: String) {
      self.id = id
      self.icon = icon
      self.title = title
    }
  }
  private let items: [Item]
  @Binding private var selection: ID
  @State private var more = (before: false, after: false)
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  public init(_ items: [Item], selection: Binding<ID>) {
    self.items = items
    _selection = selection
  }

  public var body: some View {
    ScrollViewReader { reader in
      ScrollView(.horizontal) {
        HStack(spacing: 0) {
          ForEach(items) { item in
            let chosen = item.id == selection
            Button {
              withAnimation(reduceMotion ? nil : NessaMotion.morph) { selection = item.id }
            } label: {
              HStack(spacing: NessaSpacing.xs) {
                NessaIcon(item.icon, size: WorkStyle.tabIcon)
                if chosen { Text(item.title).font(WorkStyle.tabTitle).lineLimit(1).fixedSize() }
              }
              .foregroundStyle(chosen ? WorkStyle.ink : WorkStyle.quietInk)
              .padding(.horizontal, WorkStyle.tabGap / 2)
              .frame(minHeight: WorkStyle.tabHeight)
              .contentShape(Rectangle())
            }
            .buttonStyle(.nessaPress)
            .accessibilityLabel(item.title)
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .id(item.id)
          }
        }
        .padding(.horizontal, WorkStyle.tabInset)
      }
      .scrollIndicators(.hidden)
      .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
      .onScrollGeometryChange(for: [Bool].self) { geometry in
        [
          geometry.visibleRect.minX > WorkStyle.tabInset,
          geometry.visibleRect.maxX < geometry.contentSize.width - WorkStyle.tabInset,
        ]
      } action: { _, hidden in
        more = (hidden[0], hidden[1])
      }
      // The open tab's name makes it wider once it is chosen.
      .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.width } action: { _, _ in
        reader.scrollTo(selection, anchor: .center)
      }
      // Icons past an edge fade there, so the row reads as one that goes on.
      .mask {
        HStack(spacing: 0) {
          fade(more.before, from: .leading)
          Rectangle()
          fade(more.after, from: .trailing)
        }
      }
      .onChange(of: selection, initial: true) { _, chosen in
        withAnimation(reduceMotion ? nil : NessaMotion.standard()) { reader.scrollTo(chosen, anchor: .center) }
      }
    }
    .sensoryFeedback(.selection, trigger: selection)
  }

  private func fade(_ on: Bool, from edge: UnitPoint) -> some View {
    LinearGradient(
      colors: [.black.opacity(on ? 0 : 1), .black], startPoint: edge,
      endPoint: edge == .leading ? .trailing : .leading
    )
    .frame(width: WorkStyle.tabFade)
  }
}

/// A list's quiet group name.
public struct WorkGroupTitle: View {
  private let text: String
  public init(_ text: String) { self.text = text }
  public var body: some View {
    Text(text)
      .font(WorkStyle.group)
      .foregroundStyle(WorkStyle.faintInk)
      .padding(.horizontal, WorkStyle.rowInset)
      .padding(.top, NessaSpacing.sm)
      .padding(.bottom, NessaSpacing.xxs)
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityAddTraits(.isHeader)
  }
}

/// One thing in a work list: a leading mark, a title, one quiet line and a quiet trailing word.
public struct WorkRow<Mark: View>: View {
  private let title: String
  private let detail: String?
  private let trailing: String?
  private let chosen: Bool
  private let detailInk: Color
  private let mark: Mark
  @Environment(\.dynamicTypeSize) private var textSize
  public init(
    _ title: String, detail: String? = nil, trailing: String? = nil, chosen: Bool = false,
    detailInk: Color = WorkStyle.quietInk, @ViewBuilder mark: () -> Mark
  ) {
    self.title = title
    self.detail = detail
    self.trailing = trailing
    self.chosen = chosen
    self.detailInk = detailInk
    self.mark = mark()
  }
  public var body: some View {
    HStack(spacing: WorkStyle.rowGap) {
      mark.foregroundStyle(WorkStyle.quietInk)
      NessaNameAndEnd(gap: WorkStyle.rowGap) {
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(WorkStyle.rowTitle).foregroundStyle(WorkStyle.ink)
          if let detail, !detail.isEmpty {
            Text(detail).font(WorkStyle.rowDetail).foregroundStyle(detailInk)
          }
        }
        .lineLimit(textSize.isAccessibilitySize ? 2 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        if let trailing {
          Text(trailing).font(WorkStyle.rowDetail).foregroundStyle(WorkStyle.faintInk)
            .lineLimit(1).fixedSize()
        }
      }
    }
    .padding(.horizontal, WorkStyle.rowInset)
    .padding(.vertical, 6)
    .frame(minHeight: WorkStyle.rowHeight)
    .background(
      chosen ? WorkStyle.chosenFill : .clear,
      in: RoundedRectangle(cornerRadius: WorkStyle.rowRadius, style: .continuous)
    )
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }
}

extension View {
  /// Lights the row of the thing open beside its list, `outset` past the row's own sides.
  public func workChosen(_ chosen: Bool, outset: CGFloat = NessaSpacing.xs) -> some View {
    background {
      if chosen {
        RoundedRectangle(cornerRadius: WorkStyle.rowRadius, style: .continuous)
          .fill(WorkStyle.chosenFill)
          .padding(.horizontal, -outset)
      }
    }
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }
}

/// A screen's one or two large actions, side by side at one size; `primary` is the light one.
public struct WorkButtonStyle: ButtonStyle {
  private let primary: Bool
  @Environment(\.isEnabled) private var enabled
  public init(primary: Bool = false) { self.primary = primary }
  public func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(WorkStyle.button)
      .lineLimit(1)
      .minimumScaleFactor(0.8)
      .foregroundStyle(primary ? MessagesStyle.outgoingInk : WorkStyle.ink)
      .padding(.horizontal, NessaSpacing.md)
      .frame(maxWidth: .infinity, minHeight: WorkStyle.buttonHeight)
      .background(
        primary
          ? AnyShapeStyle(MessagesStyle.outgoingFill) : AnyShapeStyle(NessaColor.control),
        in: Capsule())
      .opacity(enabled ? (configuration.isPressed ? NessaMotion.pressOpacity : 1) : NessaMotion.disabledOpacity)
      .animation(NessaMotion.press, value: configuration.isPressed)
  }
}

/// A screen's large buttons at one size: side by side while every name fits, and otherwise under
/// each other, the main one, which comes last in the row, on top.
public struct WorkButtonRow: Layout {
  public init() {}

  public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ())
    -> CGSize
  {
    let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    let row = rowWidth(sizes)
    let width = proposal.width ?? row
    let gaps = CGFloat(max(sizes.count - 1, 0)) * NessaSpacing.xs
    let height =
      row <= width
      ? sizes.map(\.height).max() ?? 0 : sizes.map(\.height).reduce(0, +) + gaps
    return CGSize(width: width, height: height)
  }

  public func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    guard !subviews.isEmpty else { return }
    let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    if rowWidth(sizes) <= bounds.width {
      let count = CGFloat(subviews.count)
      let width = (bounds.width - (count - 1) * NessaSpacing.xs) / count
      for (index, view) in subviews.enumerated() {
        view.place(
          at: CGPoint(
            x: bounds.minX + CGFloat(index) * (width + NessaSpacing.xs), y: bounds.minY),
          proposal: ProposedViewSize(width: width, height: bounds.height))
      }
    } else {
      var y = bounds.minY
      for (view, size) in zip(subviews, sizes).reversed() {
        view.place(
          at: CGPoint(x: bounds.minX, y: y),
          proposal: ProposedViewSize(width: bounds.width, height: size.height))
        y += size.height + NessaSpacing.xs
      }
    }
  }

  private func rowWidth(_ sizes: [CGSize]) -> CGFloat {
    let count = CGFloat(sizes.count)
    return (sizes.map(\.width).max() ?? 0) * count + max(count - 1, 0) * NessaSpacing.xs
  }
}

/// The plus and minus counts of a change.
public struct WorkCounts: View {
  private let additions: Int
  private let deletions: Int
  public init(additions: Int, deletions: Int) {
    self.additions = additions
    self.deletions = deletions
  }
  public var body: some View {
    HStack(spacing: NessaSpacing.xxs) {
      if additions > 0 { Text(verbatim: "+\(additions)").foregroundStyle(WorkStyle.addedInk) }
      if deletions > 0 { Text(verbatim: "−\(deletions)").foregroundStyle(WorkStyle.removedInk) }
    }
    .font(WorkStyle.rowDetail.monospacedDigit())
    .fixedSize()
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(additions) added, \(deletions) removed")
  }
}

/// What a screen says when it has nothing to show, with one way on.
public struct WorkNotice: View {
  private let title: String
  private let detail: String?
  private let action: (title: String, run: () -> Void)?
  public init(_ title: String, detail: String? = nil, action: (title: String, run: () -> Void)? = nil)
  {
    self.title = title
    self.detail = detail
    self.action = action
  }
  public var body: some View {
    VStack(spacing: NessaSpacing.xs) {
      Text(title).font(WorkStyle.rowTitle).foregroundStyle(WorkStyle.ink)
      if let detail {
        Text(detail).font(WorkStyle.rowDetail).foregroundStyle(WorkStyle.quietInk)
      }
      if let action {
        Button(action.title, action: action.run)
          .font(WorkStyle.rowTitle)
          .foregroundStyle(WorkStyle.ink)
          .frame(minHeight: WorkStyle.fieldHeight)
      }
    }
    .multilineTextAlignment(.center)
    .padding(.horizontal, NessaSpacing.xl)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

/// A work screen beside a list on an opened Duo: its title's line, and the edge its actions
/// stand on.
public enum WorkScreenStyle {
  public static let titleHeight: CGFloat = 60
  /// From the screen's top edge, so every column's title stands on the line of the system's bar.
  public static let titleTop: CGFloat = 18
  public static let rail: CGFloat = 60
  /// An action beside a list's title, narrower than on the right edge so the title has room.
  public static let listAction: CGFloat = 36
  /// How far down an opened Duo's own clock and battery reach on its right edge, with room for
  /// a card any app may put up there.
  public static let clockHeight: CGFloat = 196
  /// How far in from the right edge they reach on a Duo held upright, with the same room for a
  /// card. Always kept: an app is not told when another one has a card up.
  public static let clockWidth: CGFloat = 196
  /// The room a title beside the right edge's actions leaves for them.
  public static func titleTrailing(_ insets: EdgeInsets) -> CGFloat {
    insets.trailing > 0 ? 0 : clockWidth - rail
  }
  /// Where the actions on the right edge start: under the clock, which stands on that edge or,
  /// on a Duo held upright, above everything.
  public static func railTop(_ insets: EdgeInsets) -> CGFloat {
    insets.trailing > 0 ? clockHeight : max(titleTop + titleHeight, insets.top)
  }
  public static let railGap: CGFloat = 2
  /// The lit circle around an icon on the right edge.
  public static let edgeMark: CGFloat = 36
}
