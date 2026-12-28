import NessaDesignSystem
import SwiftUI

/// A pushed page's title, in the bar's leading corner beside the back button, bold and bare,
/// rather than as a large title under it, so the page's content starts higher. On iOS 26 a
/// bar item gets a glass capsule of its own, which a title should not wear. It takes the
/// principal place's job, so that place holds nothing.
struct BarTitle: ToolbarContent {
  let text: String
  var detail: String? = nil
  var maxWidth = MessagesStyle.barTitleMaxWidth
  init(_ text: String, detail: String? = nil, maxWidth: CGFloat = MessagesStyle.barTitleMaxWidth) {
    self.text = text
    self.detail = detail
    self.maxWidth = maxWidth
  }

  var body: some ToolbarContent {
    LeadingBarItem { BarTitleText(text: text, detail: detail, maxWidth: maxWidth) }
  }
}

private struct BarTitleText: View {
  let text: String
  let detail: String?
  let maxWidth: CGFloat
  @Environment(\.workColumn) private var column

  var body: some View {
    // At its own width up to a cap: a bar item is otherwise measured narrow and the title cut
    // to "A…", while an uncapped long title crowds the bar's buttons into an overflow menu.
    VStack(alignment: .leading, spacing: 0) {
      Text(text).font(detail == nil ? MessagesStyle.barTitle : MessagesStyle.headerName)
        .foregroundStyle(MessagesStyle.foreground)
      if let detail {
        Text(detail).font(MessagesStyle.caption).foregroundStyle(MessagesStyle.secondary)
      }
    }
    .lineLimit(1)
    .frame(
      maxWidth: column == .list ? min(maxWidth, MessagesStyle.listTitleMaxWidth) : maxWidth,
      alignment: .leading
    )
    .fixedSize()
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }
}

/// What stands in the bar's leading corner beside Back, bare: no glass of its own, and nothing
/// left in the principal place.
struct LeadingBarItem<Content: View>: ToolbarContent {
  @ViewBuilder let content: Content

  var body: some ToolbarContent {
    #if os(iOS)
      if #available(iOS 26.0, *) {
        ToolbarItem(placement: .topBarLeading) { item }.sharedBackgroundVisibility(.hidden)
      } else {
        ToolbarItem(placement: .topBarLeading) { item }
      }
      ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
    #else
      ToolbarItem(placement: .navigation) { item }
    #endif
  }

  private var item: some View { ColumnLed { content } }
}

/// What an opened Duo's column adds, for a screen whose title is not in the bar's corner.
struct ColumnBarItem: ToolbarContent {
  let actions: [WorkAction]

  var body: some ToolbarContent {
    if !actions.isEmpty {
      ToolbarItemGroup(placement: .navigation) { WorkActionButtons(actions, inBar: true) }
    }
  }
}

/// What an opened Duo's column adds, in front of the bar's own content.
private struct ColumnLed<Content: View>: View {
  @ViewBuilder let content: Content
  @Environment(\.columnActions) private var actions

  var body: some View {
    if actions.isEmpty {
      content
    } else {
      HStack(spacing: 0) {
        WorkActionButtons(actions, width: WorkScreenStyle.listAction)
        content.padding(.leading, NessaSpacing.xxs)
      }
    }
  }
}
