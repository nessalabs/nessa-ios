import NessaDesignSystem
import SwiftUI

/// One message a link asked for.
struct SoughtMessage: Hashable {
  let chat: GatewayItemID
  let turn: ChatAddress.Turn
}

/// Where the thread scrolls to for a message a link asked for, which stays marked for a moment.
struct SoughtMark: ViewModifier {
  static let id = "thread-sought"
  let on: Bool

  func body(content: Content) -> some View {
    content
      .background { if on { Glow() } }
      .overlay(alignment: .top) {
        if on { Color.clear.frame(height: 0).id(Self.id).accessibilityHidden(true) }
      }
  }

  private struct Glow: View {
    @State private var lit = true
    var body: some View {
      RoundedRectangle(cornerRadius: NessaRadius.row, style: .continuous)
        .fill(NessaColor.control)
        .padding(-NessaSpacing.xs)
        .opacity(lit ? 1 : 0)
        .task {
          try? await Task.sleep(for: .seconds(MessagesStyle.soughtTime))
          withAnimation(NessaMotion.standard()) { lit = false }
        }
    }
  }
}
