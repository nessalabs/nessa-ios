import SwiftUI

/// Renders a plan's done, working, and coming steps using Nessa's own marks.
///
/// Supports a `.compact` style for inline chat summaries and a `.full` style for
/// expanded plan sheets.
public struct NessaStepList: View {
  public enum Status: Sendable, Equatable, Hashable {
    case done
    case working
    case coming

    var accessibilityLabel: String {
      switch self {
      case .done: "Done"
      case .working: "In progress"
      case .coming: "Upcoming"
      }
    }
  }

  public enum Style: Sendable, Equatable, Hashable {
    case compact
    case full
  }

  public struct Step: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let title: String
    public let detail: String?
    public let status: Status

    public init(
      id: String,
      title: String,
      detail: String? = nil,
      status: Status
    ) {
      self.id = id
      self.title = title
      self.detail = detail
      self.status = status
    }
  }

  private let steps: [Step]
  private let style: Style
  private let compactLimit: Int

  public init(
    steps: [Step],
    style: Style = .compact,
    compactLimit: Int = 3
  ) {
    self.steps = steps
    self.style = style
    self.compactLimit = max(compactLimit, 1)
  }

  public var body: some View {
    if !steps.isEmpty {
      let visible = visibleSteps
      let hiddenCount = max(steps.count - visible.count, 0)

      VStack(alignment: .leading, spacing: style == .compact ? NessaSpacing.xs : NessaSpacing.sm) {
        ForEach(visible) { step in
          stepRow(step)
        }

        if hiddenCount > 0 {
          NessaCountLabel("+\(hiddenCount) more")
            .padding(.leading, 24)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private var visibleSteps: [Step] {
    guard style == .compact, steps.count > compactLimit else {
      return steps
    }
    return Array(steps.prefix(compactLimit))
  }

  @ViewBuilder
  private func stepRow(_ step: Step) -> some View {
    HStack(alignment: .top, spacing: NessaSpacing.xs) {
      stepMark(for: step.status)
        .padding(.top, 2)

      VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
        Text(step.title)
          .nessaFont(style == .compact ? .secondLine : .text)
          .foregroundStyle(step.status == .coming ? NessaColor.quietInk : NessaColor.ink)
          .lineLimit(style == .compact ? 1 : nil)

        if style == .full, let detail = step.detail, !detail.isEmpty {
          Text(detail)
            .nessaFont(.secondLine)
            .foregroundStyle(NessaColor.quietInk)
        }
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(step.status.accessibilityLabel): \(step.title)")
    .accessibilityValue(style == .full ? (step.detail ?? "") : "")
  }

  @ViewBuilder
  private func stepMark(for status: Status) -> some View {
    switch status {
    case .done:
      ZStack {
        Circle()
          .fill(NessaColor.ink)
        NessaIcon(.check, size: 10, weight: 2.0)
          .foregroundStyle(NessaColor.ground)
      }
      .frame(width: 16, height: 16)
      .accessibilityHidden(true)

    case .working:
      NessaProgressRing(mode: .indeterminate, lineWidth: 2)
        .frame(width: 16, height: 16)
        .accessibilityHidden(true)

    case .coming:
      Circle()
        .strokeBorder(NessaColor.quietInk, lineWidth: 1.4)
        .frame(width: 16, height: 16)
        .accessibilityHidden(true)
    }
  }
}

// MARK: - Previews

private struct NessaStepListPreview: View {
  private let sampleSteps: [NessaStepList.Step] = [
    .init(id: "1", title: "Define semantic color and spacing tokens", detail: "Dark and light appearances", status: .done),
    .init(id: "2", title: "Build design system primitives", detail: "12 files with previews", status: .done),
    .init(id: "3", title: "Implement composite components", detail: "Bottom bar, tabs, composer, sheets", status: .working),
    .init(id: "4", title: "Wire layouts and adaptive shells", detail: "Phone, open Duo, and closed Duo", status: .coming),
    .init(id: "5", title: "Run verification suite across all targets", status: .coming),
  ]

  var body: some View {
    VStack(spacing: NessaSpacing.md) {
      NessaCard {
        NessaStepList(steps: sampleSteps, style: .compact)
      }

      NessaCard {
        NessaStepList(steps: sampleSteps, style: .full)
      }

      NessaStepList(steps: [], style: .compact)
    }
    .padding(NessaSpacing.md)
    .background(NessaColor.ground)
  }
}

#Preview("StepList — Dark") {
  NessaStepListPreview()
    .preferredColorScheme(.dark)
}

#Preview("StepList — Light") {
  NessaStepListPreview()
    .preferredColorScheme(.light)
}

#Preview("StepList — Accessibility XXL") {
  NessaStepListPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}
