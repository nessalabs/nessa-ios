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
/// content and an optional bar at the foot (buttons there use `workFoot()`). Alone it uses the phone's own bar; beside a list on
/// an opened Duo it draws the title itself and keeps the actions on the right edge, where the
/// thumb is.
struct WorkScreen<Content: View, Foot: View>: View {
  let title: String
  var detail: String? = nil
  var actions: [WorkAction] = []
  @ViewBuilder let content: Content
  @ViewBuilder let foot: Foot
  @Environment(\.workColumn) private var column
  @Environment(\.columnActions) private var columnActions
  @Environment(\.nessaScreenInsets) private var screenInsets

  var body: some View {
    Group {
      if column == .detail { beside } else { alone }
    }
    .background(NessaColor.background)
  }

  private var alone: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .messagesBar(edge: .bottom) {
        foot
      }
      .navigationTitle(title)
      .nessaInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .principal) {
          VStack(spacing: 0) {
            Text(title).font(MessagesStyle.headerName).foregroundStyle(WorkStyle.ink)
            if let detail {
              Text(detail).font(MessagesStyle.caption).foregroundStyle(WorkStyle.quietInk)
            }
          }
          .lineLimit(1)
          .accessibilityElement(children: .combine)
          .accessibilityAddTraits(.isHeader)
        }
        ToolbarItemGroup(placement: .automatic) { buttons(actions) }
      }
  }

  private var beside: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 0) {
        VStack(alignment: .leading, spacing: 0) {
          Text(title).font(MessagesStyle.title).foregroundStyle(WorkStyle.ink)
          if let detail {
            Text(detail).font(MessagesStyle.caption).foregroundStyle(WorkStyle.quietInk)
          }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .padding(.horizontal, WorkStyle.horizontal)
        .frame(height: WorkScreenStyle.titleHeight)
        content.frame(maxWidth: .infinity, maxHeight: .infinity)
        foot
      }
      VStack(spacing: WorkScreenStyle.railGap) {
        buttons(columnActions + actions)
        Spacer(minLength: 0)
      }
      .padding(.top, WorkScreenStyle.titleHeight)
      // The phone keeps a strip of the right edge for the clock; the actions stand under it.
      .frame(width: max(WorkScreenStyle.rail, screenInsets.trailing))
    }
    .ignoresSafeArea(.container, edges: .trailing)
    .navigationTitle("")
    #if os(iOS)
      .toolbar(.hidden, for: .navigationBar)
    #endif
  }

  private func buttons(_ actions: [WorkAction]) -> some View {
    ForEach(actions) { action in
      Group {
        if action.menu.isEmpty {
          Button(action: action.run) { mark(action) }
        } else {
          Menu {
            ForEach(action.menu) { item in
              Button(action: item.run) {
                if item.chosen { Label(item.id, systemImage: "checkmark") } else { Text(item.id) }
              }
              .disabled(!item.enabled)
            }
          } label: {
            mark(action)
          }
        }
      }
      .buttonStyle(.nessaPress)
      .disabled(!action.enabled)
      .accessibilityLabel(action.id)
      .accessibilityAddTraits(action.chosen ? .isSelected : [])
    }
  }

  private func mark(_ action: WorkAction) -> some View {
    NessaIcon(action.icon, size: WorkStyle.tabIcon)
      .foregroundStyle(action.chosen ? NessaColor.accentInk : WorkStyle.ink)
      .frame(width: WorkStyle.tabHeight, height: WorkStyle.tabHeight)
      .contentShape(Rectangle())
  }
}

extension View {
  /// The space around buttons at a work screen's foot. A message box brings its own.
  func workFoot() -> some View {
    padding(.horizontal, WorkStyle.horizontal).padding(.vertical, NessaSpacing.xs)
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
