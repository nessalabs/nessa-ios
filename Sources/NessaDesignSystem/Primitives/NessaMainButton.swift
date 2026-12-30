import SwiftUI

/// Primary or quiet capsule action button that adapts to `\.nessaMetrics` and Dynamic Type.
public struct NessaMainButton: View {
  public enum Variant: Sendable, Equatable, Hashable {
    case primary
    case quiet
  }

  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.isEnabled) private var isEnabled

  private let title: String
  private let variant: Variant
  private let icon: NessaIconName?
  private let isFullWidth: Bool
  private let action: () -> Void

  public init(
    _ title: String,
    variant: Variant = .primary,
    icon: NessaIconName? = nil,
    isFullWidth: Bool = true,
    action: @escaping () -> Void
  ) {
    self.title = title
    self.variant = variant
    self.icon = icon
    self.isFullWidth = isFullWidth
    self.action = action
  }

  public var body: some View {
    Button(action: action) {
      HStack(spacing: NessaSpacing.xs) {
        if let icon {
          NessaIcon(icon, size: 18)
        }
        Text(title)
          .nessaFont(.textSemibold)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
      }
      .foregroundStyle(foregroundColor)
      .padding(.horizontal, NessaSpacing.md)
      .padding(.vertical, NessaSpacing.xs)
      .frame(maxWidth: isFullWidth ? .infinity : nil, minHeight: metrics.mainButtonHeight)
      .background(fill, in: Capsule())
      .frame(minHeight: max(metrics.mainButtonHeight, metrics.minTapTarget))
      .contentShape(Rectangle())
    }
    .buttonStyle(NessaPressStyle(dimsDisabled: false))
  }

  private var foregroundColor: Color {
    switch variant {
    case _ where !isEnabled: NessaColor.quietInk
    case .primary: MessagesStyle.outgoingInk
    case .quiet: NessaColor.ink
    }
  }

  private var fill: AnyShapeStyle {
    switch variant {
    case .primary where isEnabled: AnyShapeStyle(MessagesStyle.outgoingFill)
    default: AnyShapeStyle(NessaColor.control)
    }
  }
}

// MARK: - Previews

private struct NessaMainButtonPreview: View {
  var body: some View {
    VStack(spacing: NessaSpacing.md) {
      NessaMainButton("Send answer", variant: .primary) {}
      NessaMainButton("Review changes", variant: .quiet, icon: .diff) {}
      NessaMainButton("Disabled", variant: .primary) {}
        .disabled(true)
    }
    .padding(NessaSpacing.lg)
    .background(NessaColor.ground)
  }
}

#Preview("MainButton — Dark") {
  NessaMainButtonPreview()
    .preferredColorScheme(.dark)
}

#Preview("MainButton — Light") {
  NessaMainButtonPreview()
    .preferredColorScheme(.light)
}

#Preview("MainButton — Accessibility XXL") {
  NessaMainButtonPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}
