import SwiftUI

private struct NessaButtonIdealSingleLineKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  var nessaButtonIdealSingleLine: Bool {
    get { self[NessaButtonIdealSingleLineKey.self] }
    set { self[NessaButtonIdealSingleLineKey.self] = newValue }
  }
}

/// Primary or quiet capsule action button that adapts to `\.nessaMetrics` and Dynamic Type.
public struct NessaMainButton: View {
  public enum Variant: Sendable, Equatable, Hashable {
    case primary
    case quiet
  }

  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.nessaButtonIdealSingleLine) private var idealSingleLine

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
          .lineLimit(idealSingleLine ? 1 : nil)
          .fixedSize(horizontal: idealSingleLine, vertical: true)
      }
      .foregroundStyle(foregroundColor)
      .padding(.horizontal, NessaSpacing.md)
      .padding(.vertical, NessaSpacing.xs)
      .frame(maxWidth: isFullWidth ? .infinity : nil, minHeight: metrics.mainButtonHeight)
      .background(fill, in: Capsule())
      .frame(minHeight: max(metrics.mainButtonHeight, metrics.minTapTarget))
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
  }

  private var foregroundColor: Color {
    switch variant {
    case .primary: MessagesStyle.outgoingInk
    case .quiet: NessaColor.ink
    }
  }

  private var fill: AnyShapeStyle {
    switch variant {
    case .primary: AnyShapeStyle(MessagesStyle.outgoingFill)
    case .quiet: AnyShapeStyle(NessaColor.control)
    }
  }
}

/// Lays two buttons side-by-side when they fit, or stacks them vertically when labels are
/// too wide or under accessibility text sizes.
public struct NessaButtonPair<First: View, Second: View>: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  private let spacing: CGFloat
  private let first: First
  private let second: Second

  public init(
    spacing: CGFloat = NessaSpacing.xs,
    @ViewBuilder first: () -> First,
    @ViewBuilder second: () -> Second
  ) {
    self.spacing = spacing
    self.first = first()
    self.second = second()
  }

  public var body: some View {
    if dynamicTypeSize.isAccessibilitySize {
      stacked
    } else {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: spacing) {
          first
          second
        }
        .environment(\.nessaButtonIdealSingleLine, true)

        stacked
      }
    }
  }

  private var stacked: some View {
    VStack(spacing: spacing) {
      second
      first
    }
  }
}

extension NessaButtonPair where First == NessaMainButton, Second == NessaMainButton {
  /// Convenience pair of a quiet secondary button and a primary confirmation button.
  ///
  /// Side-by-side shows secondary on the leading edge and primary on the trailing edge;
  /// stacked places the primary button on top.
  public init(
    secondaryTitle: String,
    secondaryAction: @escaping () -> Void,
    primaryTitle: String,
    primaryAction: @escaping () -> Void,
    spacing: CGFloat = NessaSpacing.xs
  ) {
    self.init(
      spacing: spacing,
      first: { NessaMainButton(secondaryTitle, variant: .quiet, action: secondaryAction) },
      second: { NessaMainButton(primaryTitle, variant: .primary, action: primaryAction) }
    )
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
      NessaButtonPair(
        secondaryTitle: "Cancel",
        secondaryAction: {},
        primaryTitle: "Merge",
        primaryAction: {}
      )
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

#Preview("MainButton — Long Labels") {
  VStack(spacing: NessaSpacing.md) {
    NessaButtonPair(
      secondaryTitle: "Keep working on this branch",
      secondaryAction: {},
      primaryTitle: "Approve and merge pull request",
      primaryAction: {}
    )
  }
  .padding(NessaSpacing.lg)
  .background(NessaColor.ground)
  .preferredColorScheme(.dark)
}
