import NessaDesignSystem
import SwiftUI

/// One action of a work screen: an icon with a name. With a `menu` it opens those actions, where
/// a `chosen` one has the check mark.
struct WorkAction: Identifiable {
  let id: String
  let icon: NessaIconName
  var chosen = false
  var enabled = true
  let run: () -> Void
  var menu: [WorkAction] = []
  init(
    _ name: String, icon: NessaIconName, chosen: Bool = false, enabled: Bool = true,
    run: @escaping () -> Void
  ) {
    self.id = name
    self.icon = icon
    self.chosen = chosen
    self.enabled = enabled
    self.run = run
  }
  init(_ name: String, icon: NessaIconName, menu: [WorkAction]) {
    self.init(name, icon: icon, enabled: !menu.isEmpty) {}
    self.menu = menu
  }
}

/// The frame every opened thing stands in: its name, one quiet line, up to three actions, the
/// content and an optional bar at the foot (buttons there use `workFoot()`). Alone it uses the
/// phone's own bar; in a column of an opened Duo it draws its own.
struct WorkScreen<Content: View, Foot: View>: View {
  let title: String
  var detail: String? = nil
  var actions: [WorkAction] = []
  @ViewBuilder let content: Content
  @ViewBuilder let foot: Foot
  @Environment(\.workColumn) private var column
  @Environment(\.columnActions) private var columnActions

  var body: some View {
    Group {
      switch column {
      case .detail: DetailColumn(actions: actions) { name } content: { framed }
      case .list: inList
      case .alone: alone
      }
    }
    .background(NessaColor.background)
  }

  private var framed: some View {
    VStack(spacing: 0) {
      content.frame(maxWidth: .infinity, maxHeight: .infinity)
      foot
    }
  }

  private var name: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title).font(MessagesStyle.title).foregroundStyle(WorkStyle.ink)
      if let detail {
        Text(detail).font(MessagesStyle.caption).foregroundStyle(WorkStyle.quietInk)
      }
    }
    .lineLimit(1)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }

  /// A bar that holds nothing by its type would take the whole height.
  @ViewBuilder private var overFoot: some View {
    let filled = content.frame(maxWidth: .infinity, maxHeight: .infinity)
    if Foot.self == EmptyView.self {
      filled
    } else {
      filled.messagesBar(edge: .bottom) { foot }
    }
  }

  private var alone: some View {
    overFoot
      .navigationTitle(title)
      .nessaInlineNavigationTitle()
      .toolbar {
        BarTitle(
          title, detail: detail,
          maxWidth: actions.count > 1 ? StepsStyle.titleWidthCrowded : StepsStyle.titleWidth)
        ToolbarItemGroup(placement: .automatic) { WorkActionButtons(actions, inBar: true) }
      }
  }

  /// The system's bar moves a title it can't fit into a menu; this one shortens it instead.
  private var inList: some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        WorkActionButtons(columnActions, width: WorkScreenStyle.listAction)
        name
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.leading, columnActions.isEmpty ? NessaSpacing.xs : NessaSpacing.xxs)
        WorkActionButtons(actions, width: WorkScreenStyle.listAction)
      }
      .padding(.horizontal, NessaSpacing.xs)
      .modifier(TitleLine())
      framed
    }
    .ignoresSafeArea(.container, edges: .top)
    .columnBarHidden()
  }
}

/// The right column of an opened Duo: the title line, the thing under it, and the actions on
/// the right edge, where the thumb is.
struct DetailColumn<Title: View, Content: View>: View {
  let actions: [WorkAction]
  /// Steps aside while a message's menu covers the column.
  var hidden = false
  @ViewBuilder let title: Title
  @ViewBuilder let content: Content
  @Environment(\.columnActions) private var columnActions
  @Environment(\.nessaScreenInsets) private var screenInsets
  @Environment(\.nessaClockWide) private var clockWide

  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 0) {
        title
          .padding(.horizontal, WorkStyle.horizontal)
          .padding(.trailing, WorkScreenStyle.titleTrailing(screenInsets, wide: clockWide))
          .modifier(TitleLine())
          .modifier(Aside(hidden: hidden))
        content
      }
      // Exactly the column's width, whatever the content asks for.
      .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      VStack(spacing: WorkScreenStyle.railGap) {
        WorkActionButtons(columnActions + actions)
        Spacer(minLength: 0)
      }
      .padding(.top, WorkScreenStyle.railTop(screenInsets))
      .frame(width: max(WorkScreenStyle.rail, screenInsets.trailing))
      .modifier(Aside(hidden: hidden))
    }
    .ignoresSafeArea(.container, edges: [.top, .trailing])
    .columnBarHidden()
  }
}

/// Where a column's title stands: on one line with the system's bar in the column beside it.
private struct TitleLine: ViewModifier {
  @Environment(\.nessaScreenInsets) private var insets
  func body(content: Content) -> some View {
    content
      .frame(height: WorkScreenStyle.titleHeight)
      .padding(.top, WorkScreenStyle.titleTop)
      .frame(minHeight: insets.top, alignment: .top)
      // What scrolls under it reaches the screen's edge: the title and its buttons stay above.
      .zIndex(1)
  }
}

private struct Aside: ViewModifier {
  let hidden: Bool
  func body(content: Content) -> some View {
    content.opacity(hidden ? 0 : 1).allowsHitTesting(!hidden).accessibilityHidden(hidden)
  }
}

struct WorkActionButtons: View {
  private let actions: [WorkAction]
  private let inBar: Bool
  private let width: CGFloat
  init(
    _ actions: [WorkAction], inBar: Bool = false, width: CGFloat = WorkStyle.tabHeight
  ) {
    self.actions = actions
    self.width = width
    self.inBar = inBar
  }

  var body: some View {
    ForEach(actions) { action in
      Group {
        if action.menu.isEmpty {
          Button(action: action.run) { label(action) }
        } else {
          Menu {
            ForEach(action.menu) { item in
              Button(action: item.run) {
                if item.chosen { Label(item.id, systemImage: "checkmark") } else { Text(item.id) }
              }
              .disabled(!item.enabled)
            }
          } label: {
            label(action)
          }
        }
      }
      .buttonStyle(.nessaPress)
      .disabled(!action.enabled)
      .accessibilityLabel(action.id)
      .accessibilityAddTraits(action.chosen ? .isSelected : [])
    }
  }

  /// The bar rounds a bare icon itself, and stretches one that brings its size.
  @ViewBuilder private func label(_ action: WorkAction) -> some View {
    if inBar { icon(action) } else { mark(action) }
  }

  private func icon(_ action: WorkAction) -> some View {
    NessaIcon(action.icon, size: WorkStyle.tabIcon)
      .foregroundStyle(action.chosen ? NessaColor.accentInk : WorkStyle.ink)
  }

  private func mark(_ action: WorkAction) -> some View {
    icon(action)
      .frame(width: width, height: WorkStyle.tabHeight)
      .contentShape(Rectangle())
  }
}

extension View {
  /// For a screen that draws its own bar in its column.
  fileprivate func columnBarHidden() -> some View {
    navigationTitle("")
      #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
      #endif
  }
}

extension View {
  /// The space around buttons at a work screen's foot. A message box brings its own.
  func workFoot() -> some View {
    padding(.horizontal, WorkStyle.horizontal).padding(.vertical, NessaSpacing.xs)
      .messagesBarGround()
  }
}

extension WorkScreen where Foot == EmptyView {
  init(
    title: String, detail: String? = nil, actions: [WorkAction] = [],
    @ViewBuilder content: () -> Content
  ) {
    self.init(title: title, detail: detail, actions: actions, content: content) { EmptyView() }
  }
}
