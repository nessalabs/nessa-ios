import SwiftUI

/// Compact segmented control that stays only as wide as its labels.
///
/// Draws a `NessaColor.surface` capsule track with a `NessaColor.lit` active pill,
/// sized to `nessaMetrics.segmentHeight` with a >= 44 pt hit target.
public struct NessaSegments<Option: Hashable>: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Namespace private var activeIndicator

  private let options: [Option]
  @Binding private var selection: Option
  private let title: (Option) -> String

  public init(
    options: [Option],
    selection: Binding<Option>,
    title: @escaping (Option) -> String
  ) {
    self.options = options
    self._selection = selection
    self.title = title
  }

  public var body: some View {
    HStack(spacing: NessaSpacing.xxs) {
      ForEach(options, id: \.self) { option in
        let isSelected = option == selection

        Button {
          withAnimation(reduceMotion ? nil : NessaMotion.morph) {
            selection = option
          }
        } label: {
          Text(title(option))
            .nessaFont(isSelected ? .textSemibold : .secondLine)
            .foregroundStyle(isSelected ? NessaColor.ink : NessaColor.quietInk)
            .lineLimit(1)
            .padding(.horizontal, NessaSpacing.sm)
            .frame(minHeight: max(metrics.segmentHeight - 6, 25))
            .background {
              if isSelected {
                Capsule()
                  .fill(NessaColor.lit)
                  .matchedGeometryEffect(id: "selection", in: activeIndicator)
              }
            }
            .frame(minWidth: metrics.minTapTarget, minHeight: metrics.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
    .padding(.horizontal, 3)
    .background {
      if dynamicTypeSize.isAccessibilitySize {
        Capsule()
          .fill(NessaColor.surface)
      } else {
        Capsule()
          .fill(NessaColor.surface)
          .frame(height: metrics.segmentHeight)
      }
    }
    .fixedSize(horizontal: true, vertical: false)
    .accessibilityElement(children: .contain)
  }
}

// MARK: - Previews

private struct NessaSegmentsPreview: View {
  private enum Choice: String, CaseIterable {
    case files = "Files"
    case guide = "Guide"
  }

  private enum Appearance: String, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"
  }

  @State private var choice: Choice = .files
  @State private var appearance: Appearance = .system

  var body: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.md) {
      NessaSegments(options: Choice.allCases, selection: $choice) { $0.rawValue }
      NessaSegments(options: Appearance.allCases, selection: $appearance) { $0.rawValue }
    }
    .padding(NessaSpacing.lg)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(NessaColor.ground)
  }
}

#Preview("Segments — Dark") {
  NessaSegmentsPreview()
    .preferredColorScheme(.dark)
}

#Preview("Segments — Light") {
  NessaSegmentsPreview()
    .preferredColorScheme(.light)
}

#Preview("Segments — Accessibility XXL") {
  NessaSegmentsPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}

private struct NessaSegmentsLongPreview: View {
  @State private var selected = "Pull requests"

  var body: some View {
    NessaSegments(options: ["Pull requests", "Open issues"], selection: $selected) { $0 }
      .padding(NessaSpacing.lg)
      .background(NessaColor.ground)
  }
}

#Preview("Segments — Long Labels") {
  NessaSegmentsLongPreview()
    .preferredColorScheme(.dark)
}
