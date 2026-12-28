import SwiftUI

public enum AgentDetailsStyle {
  /// The agent's disc in the sheet's header row, a little smaller than the 44 pt close button
  /// it shares a centre line with.
  public static let heroAvatar: CGFloat = 36
  public static let title = Font.system(.title2, weight: .semibold)
  public static let subtitle = Font.system(.subheadline)
  public static let chip = Font.system(.footnote, weight: .medium)
  public static let chipHeight: CGFloat = 28
  public static let sectionLabel = Font.system(.caption, weight: .semibold)
  public static let sectionLabelTracking: CGFloat = 0.6
  /// Every icon at the start of a card heading or card row sits in this width, so the text
  /// after it starts at the same x whatever the glyph's own width.
  public static let sectionIconWidth: CGFloat = 16
  public static let cardRadius: CGFloat = 20
  public static let tabHeight: CGFloat = 40
  public static let tabInset: CGFloat = 3
  public static let tabLabel = Font.system(.footnote, weight: .semibold)
  public static let statusPillHeight: CGFloat = 22
}

/// A raised Nessa card: the card surface, a hairline edge, continuous corners.
public struct NessaCardSurface: ViewModifier {
  public func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: AgentDetailsStyle.cardRadius, style: .continuous)
    content.background(NessaColor.card, in: shape)
      .overlay(shape.strokeBorder(NessaColor.hairline, lineWidth: 0.5))
  }
}

/// A small capsule label: a model name, a status.
public struct NessaChip: View {
  private let text: String
  private let symbol: String?
  private let tint: Color
  public init(_ text: String, symbol: String? = nil, tint: Color = NessaColor.mutedForeground) {
    self.text = text
    self.symbol = symbol
    self.tint = tint
  }
  public var body: some View {
    HStack(spacing: NessaSpacing.xxs) {
      if let symbol { Image(systemName: symbol) }
      Text(text).lineLimit(1)
    }
    .font(AgentDetailsStyle.chip).foregroundStyle(tint)
    .padding(.horizontal, NessaSpacing.sm)
    .frame(minHeight: AgentDetailsStyle.chipHeight)
    .background(tint.opacity(0.12), in: Capsule())
    .overlay(Capsule().strokeBorder(tint.opacity(0.22), lineWidth: 0.5))
  }
}

extension View {
  public func nessaCard() -> some View { modifier(NessaCardSurface()) }
}
