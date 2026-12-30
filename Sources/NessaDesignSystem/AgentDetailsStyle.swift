import SwiftUI

public enum AgentDetailsStyle {
  public static let title = Font.system(.title2, weight: .semibold)
  public static let cardRadius: CGFloat = NessaRadius.card
  public static let tabHeight: CGFloat = 40
  public static let tabInset: CGFloat = 3
  public static let tabLabel = Font.system(.footnote, weight: .semibold)
  public static let statusPillHeight: CGFloat = 22
}

/// A raised Nessa card: the card surface, a hairline edge, continuous corners.
public struct NessaCardSurface: ViewModifier {
  public func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: AgentDetailsStyle.cardRadius, style: .continuous)
    content.background(NessaColor.surface, in: shape)
      .overlay(shape.strokeBorder(NessaColor.hairline, lineWidth: 0.5))
  }
}

extension View {
  public func nessaCard() -> some View { modifier(NessaCardSurface()) }
}
