import NessaDesignSystem
import SwiftUI

/// A sheet over the chat: its name, a way to close it, and rows that scroll.
struct StepsSheetFrame<Rows: View>: View {
  let title: String
  @ViewBuilder let rows: Rows
  @Environment(\.dismiss) private var dismiss
  @Environment(\.nessaClosePanel) private var closePanel
  @Environment(\.dynamicTypeSize) private var textSize

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) { rows }
        .padding(.horizontal, StepsStyle.sheetInset)
        .padding(.bottom, NessaSpacing.xl)
    }
    .messagesScrollEdges()
    .safeAreaInset(edge: .top, spacing: 0) {
      HStack(spacing: StepsStyle.stepGap) {
        Text(title).font(StepsStyle.sheetTitle)
          .lineLimit(textSize.isAccessibilitySize ? 3 : 1)
          .frame(maxWidth: .infinity, alignment: .leading)
          .accessibilityAddTraits(.isHeader)
        Button { if let closePanel { closePanel() } else { dismiss() } } label: {
          NessaIcon(.close, size: WorkStyle.rowIcon)
            .frame(width: WorkStyle.tabHeight, height: WorkStyle.tabHeight)
            .background(StepsStyle.closeFill, in: Circle())
        }
        .buttonStyle(.nessaPress)
        .accessibilityLabel("Close")
      }
      .padding(.horizontal, StepsStyle.sheetInset)
      .padding(.top, StepsStyle.sheetInset)
      .padding(.bottom, NessaSpacing.xs)
      .background(StepsStyle.sheetFill)
    }
    .foregroundStyle(WorkStyle.ink)
    .presentationDetents([.fraction(0.64), .large])
    .presentationDragIndicator(.visible)
    .presentationBackground(StepsStyle.sheetFill)
  }
}

/// Everything the agent did between two messages, in order.
struct StepsSheet: View {
  let run: StepRun
  /// Steps the person opened or closed; a failed one starts open.
  @State private var turned: Set<String> = []

  var body: some View {
    StepsSheetFrame(title: run.steps.count == 1 ? "1 step" : "\(run.steps.count) steps") {
      ForEach(run.steps) { step in
        StepRow(
          step: step, open: step.opens && (step.state == .failed) != turned.contains(step.id)
        ) {
          turned.formSymmetricDifference([step.id])
        }
      }
    }
  }
}

private struct StepRow: View {
  let step: ChatStep
  let open: Bool
  let turn: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(alignment: .top, spacing: StepsStyle.stepGap) {
      NessaIcon(icon, size: WorkStyle.rowIcon).foregroundStyle(WorkStyle.quietInk)
        .padding(.top, StepsStyle.stepPadding)
      VStack(alignment: .leading, spacing: 0) {
        Button {
          withAnimation(reduceMotion ? nil : NessaMotion.morph) { turn() }
        } label: {
          HStack(alignment: .firstTextBaseline, spacing: NessaSpacing.xs) {
            Text(step.words).font(StepsStyle.step).lineLimit(open ? nil : 2)
              .multilineTextAlignment(.leading)
              .frame(maxWidth: .infinity, alignment: .leading)
            if let duration = step.duration {
              Text(ChatStep.words(for: duration)).font(StepsStyle.stepTime)
                .foregroundStyle(WorkStyle.faintInk).fixedSize()
            }
          }
          .padding(.vertical, StepsStyle.stepPadding)
          .frame(minHeight: StepsStyle.lineHeight)
          .contentShape(Rectangle())
        }
        .buttonStyle(.nessaPress)
        .allowsHitTesting(step.opens)
        .accessibilityRemoveTraits(step.opens ? [] : .isButton)
        .accessibilityValue(step.opens ? (open ? "Open" : "Closed") : "")
        if open {
          StepDetail(step: step).padding(.bottom, StepsStyle.stepPadding).transition(.opacity)
        }
      }
    }
  }

  private var icon: NessaIconName {
    switch step.kind {
    case .read: .file
    case .edit: .diff
    case .search: .search
    case .run: .terminal
    case .site: .site
    case .tool: .layers
    }
  }
}

/// What is behind a step: the files read, what a helper did, what changed, or what it answered.
private struct StepDetail: View {
  let step: ChatStep

  var body: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      if step.tools.count > 1 {
        ForEach(step.tools) { quiet(StepWords.path(of: $0) ?? $0.title) }
      }
      ForEach(Array(step.inner.enumerated()), id: \.offset) { _, inner in
        quiet(inner.title)
      }
      ForEach(Array(step.changes.enumerated()), id: \.offset) { _, change in
        if step.changes.count > 1 { quiet(change.path) }
        ExactChange(change: change)
      }
      if let output = step.output { StepOutputView(output: StepOutput(output)) }
    }
  }

  private func quiet(_ text: String) -> some View {
    Text(text).font(WorkStyle.rowDetail).foregroundStyle(WorkStyle.quietInk)
      .frame(maxWidth: .infinity, alignment: .leading)
      .textSelection(.enabled)
  }
}

private struct StepOutputView: View {
  let output: StepOutput

  var body: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      if output.earlier > 0 {
        Text("\(output.earlier) earlier lines are on your computer")
          .font(WorkStyle.rowDetail).foregroundStyle(WorkStyle.faintInk)
      }
      // One text, so a long answer is laid out once and selects as a whole.
      Text(colored).font(StepsStyle.exact).lineSpacing(StepsStyle.exactLeading)
        .textSelection(.enabled)
        .exactGround()
    }
  }

  private var colored: AttributedString {
    var result = AttributedString()
    for (index, line) in output.lines.enumerated() {
      var text = AttributedString((index == 0 ? "" : "\n") + line.text)
      text.foregroundColor =
        switch line.tone {
        case .plain: WorkStyle.ink
        case .quiet: WorkStyle.quietInk
        case .passed: WorkStyle.addedInk
        case .failed: WorkStyle.removedInk
        }
      result += text
    }
    return result
  }
}
