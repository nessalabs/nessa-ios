import NessaDesignSystem
import SwiftUI

/// The quiet trailing word on anything that waits on the person: "Waiting" in the
/// secondary colour, where a coloured dot used to sit. Unread is carried by weight
/// instead (see `unreadEmphasis(unread:)`), so the two can show together.
struct StatusAccessory: View {
  let waiting: Bool
  var font: Font = MessagesStyle.preview

  var body: some View {
    if waiting {
      Text("Waiting")
        .font(font)
        .foregroundStyle(MessagesStyle.secondary)
        .lineLimit(1)
        .fixedSize()
        // Its host speaks the state in its own accessibility label.
        .accessibilityHidden(true)
    }
  }
}

extension View {
  /// Unread (or otherwise asking for attention) text in the foreground colour and a heavier
  /// weight; read text in the secondary colour at the regular weight.
  func unreadEmphasis(unread: Bool) -> some View {
    fontWeight(unread ? MessagesStyle.unreadWeight : .regular)
      .foregroundStyle(unread ? MessagesStyle.foreground : MessagesStyle.secondary)
  }
}
