import NessaDesignSystem
import SwiftUI

/// The quiet trailing word on a row whose chat waits on the person: "Waiting" in the
/// secondary colour, where a coloured dot used to sit. Unread is carried by the title's
/// weight instead (see `rowTitleEmphasis(unread:)`), so a row can show both.
struct RowStatusAccessory: View {
  let waiting: Bool
  var font: Font = MessagesStyle.preview

  var body: some View {
    if waiting {
      Text("Waiting")
        .font(font)
        .foregroundStyle(MessagesStyle.secondary)
        .lineLimit(1)
        .fixedSize()
        // Rows speak their state in their own accessibility label.
        .accessibilityHidden(true)
    }
  }
}

extension View {
  /// An unread row's title in the foreground colour and a heavier weight; a read one in
  /// the secondary colour at the regular weight.
  func rowTitleEmphasis(unread: Bool) -> some View {
    fontWeight(unread ? MessagesStyle.unreadWeight : .regular)
      .foregroundStyle(unread ? MessagesStyle.foreground : MessagesStyle.secondary)
  }
}
