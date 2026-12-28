import SwiftUI

/// A task's status as a small circle: dashed for the backlog, hollow for to do, filling as
/// the work moves on, a check when done and a cross when canceled.
public struct NessaStatusGlyph: View {
  public enum Kind: Sendable, Hashable { case backlog, todo, working, review, done, canceled }
  private let kind: Kind
  private let size: CGFloat
  public init(_ kind: Kind, size: CGFloat = TasksStyle.glyph) {
    self.kind = kind
    self.size = size
  }

  public var body: some View {
    Canvas { context, canvas in
      let unit = canvas.width / 14
      let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
      let ring = Path(ellipseIn: CGRect(
        x: center.x - 5.6 * unit, y: center.y - 5.6 * unit, width: 11.2 * unit, height: 11.2 * unit))
      let stroke = TasksStyle.glyphStroke * unit
      func pie(through degrees: Double) -> Path {
        var path = Path()
        path.move(to: center)
        path.addArc(
          center: center, radius: 3.8 * unit, startAngle: .degrees(-90),
          endAngle: .degrees(-90 + degrees), clockwise: false)
        path.closeSubpath()
        return path
      }
      func disc() -> Path {
        Path(ellipseIn: CGRect(
          x: center.x - 6.3 * unit, y: center.y - 6.3 * unit, width: 12.6 * unit, height: 12.6 * unit))
      }
      let cut = StrokeStyle(lineWidth: 1.6 * unit, lineCap: .round, lineJoin: .round)
      switch kind {
      case .backlog:
        context.stroke(
          ring, with: .color(TasksStyle.backlogInk),
          style: StrokeStyle(lineWidth: stroke, dash: [2 * unit, 2.1 * unit]))
      case .todo:
        context.stroke(ring, with: .color(TasksStyle.todoInk), lineWidth: stroke)
      case .working:
        context.stroke(ring, with: .color(TasksStyle.workingInk), lineWidth: stroke)
        context.fill(pie(through: 90), with: .color(TasksStyle.workingInk))
      case .review:
        context.stroke(ring, with: .color(TasksStyle.reviewInk), lineWidth: stroke)
        context.fill(pie(through: 270), with: .color(TasksStyle.reviewInk))
      case .done:
        context.fill(disc(), with: .color(TasksStyle.doneInk))
        var check = Path()
        check.move(to: CGPoint(x: 4.4 * unit, y: 7.1 * unit))
        check.addLine(to: CGPoint(x: 6.2 * unit, y: 8.9 * unit))
        check.addLine(to: CGPoint(x: 9.7 * unit, y: 5.3 * unit))
        context.stroke(check, with: .color(TasksStyle.glyphCutout), style: cut)
      case .canceled:
        context.fill(disc(), with: .color(TasksStyle.canceledInk))
        var cross = Path()
        cross.move(to: CGPoint(x: 5 * unit, y: 5 * unit))
        cross.addLine(to: CGPoint(x: 9 * unit, y: 9 * unit))
        cross.move(to: CGPoint(x: 9 * unit, y: 5 * unit))
        cross.addLine(to: CGPoint(x: 5 * unit, y: 9 * unit))
        context.stroke(cross, with: .color(TasksStyle.glyphCutout), style: cut)
      }
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

/// A task's priority: an orange square for urgent, signal bars for high, medium and low, and
/// three quiet dashes for none.
public struct NessaPriorityGlyph: View {
  public enum Kind: Sendable, Hashable { case none, urgent, high, medium, low }
  private let kind: Kind
  private let size: CGFloat
  public init(_ kind: Kind, size: CGFloat = TasksStyle.glyph) {
    self.kind = kind
    self.size = size
  }

  public var body: some View {
    Canvas { context, canvas in
      let unit = canvas.width / 14
      switch kind {
      case .urgent:
        let square = Path(
          roundedRect: CGRect(x: unit, y: unit, width: 12 * unit, height: 12 * unit),
          cornerRadius: 3.2 * unit)
        context.fill(square, with: .color(TasksStyle.urgentInk))
        var bang = Path()
        bang.move(to: CGPoint(x: 7 * unit, y: 4 * unit))
        bang.addLine(to: CGPoint(x: 7 * unit, y: 7.6 * unit))
        bang.move(to: CGPoint(x: 7 * unit, y: 9.8 * unit))
        bang.addLine(to: CGPoint(x: 7 * unit, y: 9.9 * unit))
        context.stroke(
          bang, with: .color(TasksStyle.glyphCutout),
          style: StrokeStyle(lineWidth: 1.8 * unit, lineCap: .round))
      case .none:
        for index in 0..<3 {
          let dash = Path(
            roundedRect: CGRect(
              x: (1 + CGFloat(index) * 4.5) * unit, y: 6.25 * unit, width: 3 * unit,
              height: 1.5 * unit), cornerRadius: 0.75 * unit)
          context.fill(dash, with: .color(TasksStyle.priorityOff))
        }
      case .high, .medium, .low:
        let lit = kind == .high ? 3 : kind == .medium ? 2 : 1
        let heights: [CGFloat] = [5, 8, 11]
        for index in 0..<3 {
          let bar = Path(
            roundedRect: CGRect(
              x: (1 + CGFloat(index) * 4.5) * unit, y: (13 - heights[index]) * unit,
              width: 3 * unit, height: heights[index] * unit), cornerRadius: unit)
          context.fill(
            bar, with: .color(index < lit ? TasksStyle.priorityOn : TasksStyle.priorityOff))
        }
      }
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

/// A small rounded property chip: a glyph, a word, and an optional trailing accessory.
/// Quiet chips (dashed, dim) offer something not set yet, such as "+ Label".
public struct NessaPropertyChip<Leading: View, Trailing: View>: View {
  private let title: String
  private let quiet: Bool
  private let leading: Leading
  private let trailing: Trailing
  public init(
    _ title: String,
    quiet: Bool = false,
    @ViewBuilder leading: () -> Leading,
    @ViewBuilder trailing: () -> Trailing
  ) {
    self.title = title
    self.quiet = quiet
    self.leading = leading()
    self.trailing = trailing()
  }

  public var body: some View {
    let shape = RoundedRectangle(cornerRadius: TasksStyle.chipRadius, style: .continuous)
    HStack(spacing: TasksStyle.chipGap) {
      leading
      Text(title).lineLimit(1)
      trailing
    }
    .font(TasksStyle.chip)
    .foregroundStyle(quiet ? TasksStyle.chipQuietInk : TasksStyle.chipInk)
    .padding(.horizontal, TasksStyle.chipHorizontal)
    .frame(minHeight: TasksStyle.chipHeight)
    .background(quiet ? Color.clear : TasksStyle.chipFill, in: shape)
    .overlay {
      if quiet {
        shape.strokeBorder(
          TasksStyle.chipQuietRim,
          style: StrokeStyle(lineWidth: TasksStyle.chipRimWidth * 2, dash: TasksStyle.chipDash))
      } else {
        shape.strokeBorder(TasksStyle.chipRim, lineWidth: TasksStyle.chipRimWidth)
      }
    }
    .fixedSize()
  }
}

extension NessaPropertyChip where Trailing == EmptyView {
  public init(_ title: String, quiet: Bool = false, @ViewBuilder leading: () -> Leading) {
    self.init(title, quiet: quiet, leading: leading) { EmptyView() }
  }
}

extension NessaPropertyChip where Leading == EmptyView, Trailing == EmptyView {
  public init(_ title: String, quiet: Bool = false) {
    self.init(title, quiet: quiet, leading: { EmptyView() }, trailing: { EmptyView() })
  }
}

/// A label's coloured dot.
public struct NessaLabelDot: View {
  public init() {}
  public var body: some View {
    Circle().fill(TasksStyle.labelInk)
      .frame(width: TasksStyle.labelDot, height: TasksStyle.labelDot)
      .accessibilityHidden(true)
  }
}

/// A project's small square mark, beside its name in a breadcrumb or a picker.
public struct NessaProjectMark: View {
  public init() {}
  public var body: some View {
    RoundedRectangle(cornerRadius: TasksStyle.projectMarkRadius, style: .continuous)
      .fill(
        LinearGradient(
          colors: TasksStyle.projectMark, startPoint: .topLeading, endPoint: .bottomTrailing)
      )
      .frame(width: TasksStyle.projectMarkSize, height: TasksStyle.projectMarkSize)
      .accessibilityHidden(true)
  }
}

/// Text tabs over a hairline, the chosen one underlined, each with a quiet count.
public struct NessaUnderlineTabs<ID: Hashable>: View {
  public struct Item: Identifiable {
    public let id: ID
    public let title: String
    public let count: Int?
    public init(id: ID, title: String, count: Int? = nil) {
      self.id = id
      self.title = title
      self.count = count
    }
  }
  private let items: [Item]
  @Binding private var selection: ID
  @Namespace private var underline
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  public init(_ items: [Item], selection: Binding<ID>) {
    self.items = items
    _selection = selection
  }

  public var body: some View {
    HStack(spacing: TasksStyle.tabGap) {
      ForEach(items) { item in
        let chosen = item.id == selection
        Button {
          withAnimation(reduceMotion ? nil : NessaMotion.standard()) { selection = item.id }
        } label: {
          HStack(alignment: .firstTextBaseline, spacing: TasksStyle.tabCountGap) {
            Text(item.title).font(TasksStyle.tab)
              .foregroundStyle(chosen ? NessaColor.foreground : TasksStyle.tabInk)
            if let count = item.count, count > 0 {
              Text(count, format: .number).font(TasksStyle.tabCount.monospacedDigit())
                .foregroundStyle(TasksStyle.tabCountInk)
            }
          }
          .padding(.vertical, TasksStyle.tabVertical)
          .overlay(alignment: .bottom) {
            if chosen {
              Rectangle().fill(NessaColor.foreground).frame(height: TasksStyle.tabUnderline)
                .matchedGeometryEffect(id: "underline", in: underline)
            }
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.count.map { "\(item.title), \($0)" } ?? item.title)
        .accessibilityAddTraits(chosen ? .isSelected : [])
      }
      Spacer(minLength: 0)
    }
    .overlay(alignment: .bottom) {
      Rectangle().fill(TasksStyle.tabRule).frame(height: SettingsStyle.dividerHeight)
    }
  }
}

/// The round light button floating over a list's corner that starts something new.
public struct NessaFloatingButton: View {
  private let icon: NessaIconName
  private let label: String
  private let action: () -> Void
  public init(_ icon: NessaIconName, label: String, action: @escaping () -> Void) {
    self.icon = icon
    self.label = label
    self.action = action
  }
  public var body: some View {
    Button(action: action) {
      NessaIcon(icon, size: TasksStyle.fabIcon, weight: NessaIconStyle.stroke * 1.3)
        .foregroundStyle(NessaColor.background)
        .frame(width: TasksStyle.fab, height: TasksStyle.fab)
        .background(NessaColor.foreground, in: Circle())
        .shadow(
          color: TasksStyle.fabShadow, radius: TasksStyle.fabShadowRadius, y: TasksStyle.fabShadowY)
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel(label)
  }
}
