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
    NessaLeadingBarItem { BarTitleText(text: text, detail: detail, maxWidth: maxWidth) }
  }
}

private struct BarTitleText: View {
  let text: String
  let detail: String?
  let maxWidth: CGFloat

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
    .frame(maxWidth: maxWidth, alignment: .leading)
    .fixedSize()
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }
}

extension View {
  /// The page's name where it stands: in the phone's own bar beside Back, or on the title line
  /// of its column on an opened Duo.
  func screenBar(_ title: String) -> some View { modifier(ScreenBar(title: title)) }
}

private struct ScreenBar: ViewModifier {
  let title: String
  @Environment(\.nessaScreenPlacement) private var column

  func body(content: Content) -> some View {
    switch column {
    case .alone:
      content
        .navigationTitle(title)
        .nessaInlineNavigationTitle()
        .toolbar { BarTitle(title) }
    case .list:
      NessaListColumn { NessaScreenTitle(title) } trailing: { EmptyView() } content: { content }
    case .detail:
      NessaDetailColumn { NessaScreenTitle(title) } content: { content }
    }
  }
}
