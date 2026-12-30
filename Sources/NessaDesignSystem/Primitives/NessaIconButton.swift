import SwiftUI

extension NessaIcon {
  /// Alias matching the design system's icon kind naming.
  public typealias Kind = NessaIconName
}

/// Round icon-only button with `.quiet`, `.filled`, and `.selected` variants.
///
/// Reads `\.nessaMetrics` for its visual diameter while preserving at least a
/// 44x44 pt interactive hit target.
public struct NessaIconButton: View {
  public enum Variant: Sendable, Equatable, Hashable {
    case quiet
    case filled
    case selected
  }

  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.nessaInSystemBar) private var inSystemBar

  private let icon: NessaIconName
  private let variant: Variant
  private let accessibilityLabel: String
  private let size: CGFloat?
  private let action: () -> Void

  public init(
    _ icon: NessaIconName,
    variant: Variant = .quiet,
    accessibilityLabel: String,
    size: CGFloat? = nil,
    action: @escaping () -> Void
  ) {
    self.icon = icon
    self.variant = variant
    self.accessibilityLabel = accessibilityLabel
    self.size = size
    self.action = action
  }

  public var body: some View {
    Button(action: action) {
      if inSystemBar {
        // The bar rounds a bare icon itself and stretches one that brings its size.
        NessaIcon(icon, size: WorkStyle.tabIcon)
          .foregroundStyle(variant == .selected ? NessaColor.accentInk : NessaColor.ink)
      } else {
        round
      }
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel(accessibilityLabel)
    .accessibilityAddTraits(variant == .selected ? .isSelected : [])
  }

  private var round: some View {
    let diameter = size ?? metrics.roundButtonSize
    return NessaIcon(icon, size: max((diameter * 0.48).rounded(), 14))
      .foregroundStyle(NessaColor.ink)
      .frame(width: diameter, height: diameter)
      .background(backgroundColor, in: Circle())
      .frame(
        minWidth: max(diameter, metrics.minTapTarget),
        minHeight: max(diameter, metrics.minTapTarget)
      )
      .contentShape(Circle())
  }

  private var backgroundColor: Color {
    switch variant {
    case .quiet: .clear
    case .filled: NessaColor.control
    case .selected: NessaColor.optionChosen
    }
  }
}

// MARK: - Previews

private struct NessaIconButtonPreview: View {
  var body: some View {
    HStack(spacing: NessaSpacing.md) {
      NessaIconButton(.search, variant: .quiet, accessibilityLabel: "Search") {}
      NessaIconButton(.plus, variant: .filled, accessibilityLabel: "New chat") {}
      NessaIconButton(.filter, variant: .selected, accessibilityLabel: "Filter") {}
      NessaIconButton(.close, variant: .filled, accessibilityLabel: "Close") {}
        .disabled(true)
    }
    .padding(NessaSpacing.lg)
    .background(NessaColor.ground)
  }
}

#Preview("IconButton — Dark") {
  NessaIconButtonPreview()
    .preferredColorScheme(.dark)
}

#Preview("IconButton — Light") {
  NessaIconButtonPreview()
    .preferredColorScheme(.light)
}

#Preview("IconButton — Duo") {
  NessaIconButtonPreview()
    .environment(\.nessaMetrics, .duo)
    .preferredColorScheme(.dark)
}

#Preview("IconButton — Accessibility XXL") {
  NessaIconButtonPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}
