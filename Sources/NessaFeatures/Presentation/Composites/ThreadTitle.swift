import NessaDesignSystem
import SwiftUI

/// The chat's name with its agent's tile, as tall as the name and the line under it, opening
/// the details sheet.
struct ThreadTitle: View {
  let title: String
  let detail: String?
  /// The gateway's name for the agent.
  let agent: String?
  let onDetails: () -> Void

  var body: some View {
    Button(action: onDetails) {
      HStack(spacing: StepsStyle.titleGap) {
        NessaAgentTile(agent: agent, size: NessaAgentTileStyle.title)
        VStack(alignment: .leading, spacing: 0) {
          Text(title).font(MessagesStyle.headerName).foregroundStyle(MessagesStyle.foreground)
          if let detail {
            Text(detail).font(MessagesStyle.caption).foregroundStyle(MessagesStyle.secondary)
          }
        }
        .lineLimit(1)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(NessaPressStyle(scale: MessagesStyle.headerPressScale))
    .accessibilityElement(children: .combine)
    .accessibilityHint("Shows details")
  }
}

/// A chat's title line: in the phone's own bar beside Back, or, beside a list on an opened Duo,
/// at the top of its column with the actions on the right edge, as `WorkScreen` stands.
struct ChatHeader: ViewModifier {
  let title: ThreadTitle
  let actions: [WorkAction]
  /// Steps aside while a message's menu covers the chat.
  let hidden: Bool
  @Environment(\.workColumn) private var column
  @Environment(\.columnActions) private var columnActions
  @Environment(\.nessaScreenInsets) private var screenInsets

  func body(content: Content) -> some View {
    if column == .detail {
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 0) {
          title
            .padding(.horizontal, WorkStyle.horizontal)
            .frame(height: WorkScreenStyle.titleHeight)
            .modifier(Aside(hidden: hidden))
          content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        VStack(spacing: WorkScreenStyle.railGap) {
          ForEach(columnActions + actions) { button($0) }
          Spacer(minLength: 0)
        }
        .padding(.top, WorkScreenStyle.titleHeight)
        .frame(width: max(WorkScreenStyle.rail, screenInsets.trailing))
        .modifier(Aside(hidden: hidden))
      }
      .ignoresSafeArea(.container, edges: .trailing)
      .background(MessagesStyle.background)
      .navigationTitle("")
      #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
      #endif
    } else {
      content
        .navigationTitle(NessaScreenTitle.chat(title.title))
        .nessaInlineNavigationTitle()
        .toolbar {
          ChatBarTitle(
            title: title, width: actions.count > 1
              ? StepsStyle.titleWidthCrowded : StepsStyle.titleWidth, hidden: hidden)
          if !hidden {
            ToolbarItemGroup(placement: .automatic) {
              ForEach(actions) { button($0) }
            }
          }
        }
    }
  }

  private func button(_ action: WorkAction) -> some View {
    Button(action: action.run) {
      NessaIcon(action.icon, size: WorkStyle.tabIcon)
        .foregroundStyle(MessagesStyle.foreground)
        .frame(width: WorkStyle.tabHeight, height: WorkStyle.tabHeight)
        .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel(action.id)
  }

  private struct Aside: ViewModifier {
    let hidden: Bool
    func body(content: Content) -> some View {
      content.opacity(hidden ? 0 : 1).allowsHitTesting(!hidden).accessibilityHidden(hidden)
    }
  }
}

/// The title in the bar's leading corner, bare as `BarTitle` is.
private struct ChatBarTitle: ToolbarContent {
  let title: ThreadTitle
  let width: CGFloat
  let hidden: Bool

  var body: some ToolbarContent {
    #if os(iOS)
      if #available(iOS 26.0, *) {
        ToolbarItem(placement: .topBarLeading) { shown }.sharedBackgroundVisibility(.hidden)
      } else {
        ToolbarItem(placement: .topBarLeading) { shown }
      }
      ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
    #else
      ToolbarItem(placement: .navigation) { shown }
    #endif
  }
  private var shown: some View {
    title
      .frame(maxWidth: width, alignment: .leading)
      .fixedSize()
      .opacity(hidden ? 0 : 1)
      .disabled(hidden)
  }
}
