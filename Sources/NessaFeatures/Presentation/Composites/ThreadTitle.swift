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
  let actions: [NessaAction]
  /// Steps aside while a message's menu covers the chat.
  let hidden: Bool
  @Environment(\.nessaScreenPlacement) private var column

  func body(content: Content) -> some View {
    if column == .detail {
      NessaDetailColumn(actions: actions, hidden: hidden) { title } content: {
        content.frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .background(MessagesStyle.background)
    } else {
      content
        .navigationTitle(ScreenName.chat(title.title))
        .nessaInlineNavigationTitle()
        .toolbar {
          ChatBarTitle(
            title: title, width: actions.count > 1
              ? StepsStyle.titleWidthCrowded : StepsStyle.titleWidth, hidden: hidden)
          if !hidden {
            ToolbarItemGroup(placement: .automatic) {
              NessaActionButtons(actions, in: .bar)
            }
          }
        }
    }
  }
}

/// The chat's title in the bar's leading corner.
private struct ChatBarTitle: ToolbarContent {
  let title: ThreadTitle
  let width: CGFloat
  let hidden: Bool

  var body: some ToolbarContent {
    NessaLeadingBarItem {
      title
        .frame(maxWidth: width, alignment: .leading)
        .fixedSize()
        .opacity(hidden ? 0 : 1)
        .disabled(hidden)
    }
  }
}
