import NessaDesignSystem
import SwiftUI

/// One action of a work screen: an icon with a name.
struct WorkAction: Identifiable {
  let id: String
  let icon: NessaIconName
  var chosen = false
  var enabled = true
  let run: () -> Void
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
}

/// The frame every opened thing stands in: its name, one quiet line, up to three actions, the
/// content and an optional bar at the foot. Alone it uses the phone's own bar; beside a list on
/// an opened Duo it draws the title itself and keeps the actions on the right edge, where the
/// thumb is.
struct WorkScreen<Content: View, Foot: View>: View {
  let title: String
  var detail: String? = nil
  var actions: [WorkAction] = []
  @ViewBuilder let content: Content
  @ViewBuilder let foot: Foot
  @Environment(\.workColumn) private var column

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
        foot.padding(.horizontal, WorkStyle.horizontal).padding(.vertical, NessaSpacing.xs)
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
        ToolbarItemGroup(placement: .automatic) { buttons }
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
        foot.padding(.leading, WorkStyle.horizontal).padding(.vertical, NessaSpacing.xs)
      }
      VStack(spacing: WorkScreenStyle.railGap) {
        buttons
        Spacer(minLength: 0)
      }
      .padding(.top, WorkScreenStyle.titleHeight)
      .frame(width: WorkScreenStyle.rail)
    }
    .navigationTitle("")
  }

  private var buttons: some View {
    ForEach(actions) { action in
      Button(action: action.run) {
        NessaIcon(action.icon, size: WorkStyle.tabIcon)
          .foregroundStyle(action.chosen ? NessaColor.accentInk : WorkStyle.ink)
          .frame(width: WorkStyle.tabHeight, height: WorkStyle.tabHeight)
          .contentShape(Rectangle())
      }
      .buttonStyle(.nessaPress)
      .disabled(!action.enabled)
      .accessibilityLabel(action.id)
      .accessibilityAddTraits(action.chosen ? .isSelected : [])
    }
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
