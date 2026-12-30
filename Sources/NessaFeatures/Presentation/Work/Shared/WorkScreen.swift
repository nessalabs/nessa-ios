import NessaDesignSystem
import SwiftUI

/// The frame every opened thing stands in: its name, one quiet line, up to three actions, the
/// content and an optional bar at the foot (buttons there use `workFoot()`). Alone it uses the
/// phone's own bar; in a column of an opened Duo it draws its own.
struct WorkScreen<Content: View, Foot: View>: View {
  let title: String
  var detail: String? = nil
  var actions: [NessaAction] = []
  @ViewBuilder let content: Content
  @ViewBuilder let foot: Foot
  @Environment(\.nessaScreenPlacement) private var column

  var body: some View {
    Group {
      switch column {
      case .detail: NessaDetailColumn(actions: actions) { name } content: { framed }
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

  private var name: some View { NessaScreenTitle(title, detail: detail) }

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
          maxWidth: actions.count > 1 ? StepsStyle.titleWidthCrowded : MessagesStyle.barTitleMaxWidth)
        ToolbarItemGroup(placement: .automatic) { NessaActionButtons(actions, in: .bar) }
      }
  }

  private var inList: some View {
    NessaListColumn {
      name
    } trailing: {
      NessaActionButtons(actions, in: .title)
    } content: {
      framed
    }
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
    title: String, detail: String? = nil, actions: [NessaAction] = [],
    @ViewBuilder content: () -> Content
  ) {
    self.init(title: title, detail: detail, actions: actions, content: content) { EmptyView() }
  }
}
