import SwiftUI

/// Quiet-ink section heading with an optional item count.
public struct NessaGroupTitle: View {
  private let title: String
  private let count: Int?

  public init(_ title: String, count: Int? = nil) {
    self.title = title
    self.count = count
  }

  public var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: NessaSpacing.xs) {
      Text(title)
        .nessaFont(.secondLine)
        .foregroundStyle(NessaColor.quietInk)

      if let count {
        NessaCountLabel(count)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }
}

/// Quiet-ink age or count label rendered either as plain text or inside a subtle pill.
public struct NessaCountLabel: View {
  public enum Style: Sendable, Equatable, Hashable {
    case plain
    case pill
  }

  private let text: String
  private let style: Style

  public init(_ text: String, style: Style = .plain) {
    self.text = text
    self.style = style
  }

  public init(_ count: Int, style: Style = .plain) {
    self.text = "\(count)"
    self.style = style
  }

  public var body: some View {
    switch style {
    case .plain:
      labelText
    case .pill:
      labelText
        .padding(.horizontal, NessaSpacing.xs)
        .padding(.vertical, NessaSpacing.xxs / 2)
        .background(NessaColor.control, in: Capsule())
    }
  }

  private var labelText: some View {
    Text(text)
      .nessaFont(.count)
      .monospacedDigit()
      .foregroundStyle(NessaColor.quietInk)
  }
}

// MARK: - Previews

private struct NessaGroupTitlePreview: View {
  var body: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.md) {
      NessaGroupTitle("Working now", count: 4)
      NessaGroupTitle("Earlier")
      HStack(spacing: NessaSpacing.sm) {
        NessaCountLabel("3m ago")
        NessaCountLabel("+13", style: .pill)
        NessaCountLabel(24, style: .pill)
      }
    }
    .padding(NessaSpacing.lg)
    .background(NessaColor.ground)
  }
}

#Preview("GroupTitle — Dark") {
  NessaGroupTitlePreview()
    .preferredColorScheme(.dark)
}

#Preview("GroupTitle — Light") {
  NessaGroupTitlePreview()
    .preferredColorScheme(.light)
}

#Preview("GroupTitle — Accessibility XXL") {
  NessaGroupTitlePreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}

#Preview("GroupTitle — Long Title") {
  NessaGroupTitle("Active background sessions across connected workstations", count: 18)
    .padding(NessaSpacing.lg)
    .background(NessaColor.ground)
    .preferredColorScheme(.dark)
}
