import NessaDesignSystem
import SwiftUI

/// Where the agent's plan stands, as one row; a tap opens the plan.
struct PlanRow: View {
  let plan: NessaPlan
  let open: () -> Void

  var body: some View {
    if let current = plan.current {
      let done = plan.settled == plan.steps.count
      StepsOpenRow(icon: .tasks, title: done ? "Plan finished" : current.text, open: open) {
        Text("\(plan.settled) of \(plan.steps.count)")
          .font(WorkStyle.rowDetail.monospacedDigit())
          .foregroundStyle(WorkStyle.quietInk)
          .fixedSize()
      }
    }
  }
}

struct PlanSheet: View {
  let plan: NessaPlan

  var body: some View {
    StepsSheetFrame(title: "Plan") {
      ForEach(Array(plan.steps.enumerated()), id: \.offset) { _, step in
        HStack(alignment: .top, spacing: StepsStyle.stepGap) {
          PlanMark(status: step.status)
          VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
            Text(step.text).font(StepsStyle.step)
              .foregroundStyle(
                step.status == .running || step.status == .pending
                  ? WorkStyle.ink : WorkStyle.quietInk)
            if let note = step.note, !note.isEmpty {
              Text(note).font(WorkStyle.rowDetail).foregroundStyle(WorkStyle.faintInk)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, StepsStyle.stepPadding)
        .frame(minHeight: StepsStyle.lineHeight)
        .accessibilityElement(children: .combine)
        .accessibilityValue(step.status.spoken)
      }
    }
  }
}

private struct PlanMark: View {
  let status: NessaPlan.Step.Status
  @ScaledMetric(relativeTo: .callout) private var width = WorkStyle.rowIcon

  var body: some View {
    // Every mark takes a circle's height, or a dash would stand above its line.
    Image(systemName: "circle").hidden()
      .overlay { Image(systemName: symbol) }
      .font(StepsStyle.step)
      .foregroundStyle(ink)
      .frame(width: width)
      .accessibilityHidden(true)
  }
  private var symbol: String {
    switch status {
    case .pending: "circle"
    case .running: "circle.lefthalf.filled"
    case .done: "checkmark"
    case .failed: "xmark"
    case .skipped: "minus"
    }
  }
  private var ink: Color {
    switch status {
    case .running: WorkStyle.ink
    case .failed: WorkStyle.removedInk
    default: WorkStyle.quietInk
    }
  }
}

extension NessaPlan.Step.Status {
  fileprivate var spoken: String {
    switch self {
    case .pending: "Not started"
    case .running: "Being done"
    case .done: "Done"
    case .failed: "Failed"
    case .skipped: "Skipped"
    }
  }
}
