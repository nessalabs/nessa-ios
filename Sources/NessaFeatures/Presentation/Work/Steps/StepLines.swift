import NessaDesignSystem
import SwiftUI

/// The steps between two messages as one quiet line; a tap opens them.
struct StepRunLine: View {
  let summary: String
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      HStack(spacing: NessaSpacing.xs) {
        NessaIcon(.layers, size: StepsStyle.lineIcon)
        Text(summary).font(StepsStyle.line).lineLimit(1)
        NessaIcon(.chevronRight, size: StepsStyle.lineChevron)
      }
      .foregroundStyle(WorkStyle.quietInk)
      .padding(.horizontal, StepsStyle.lineInset)
      .frame(minHeight: StepsStyle.lineHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityHint("Shows each step")
  }
}

/// What the agent does right now, and for how long.
struct StepNowLine: View {
  let words: String
  /// When it started, on this phone's clock.
  let since: Date?
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      HStack(alignment: .firstTextBaseline, spacing: NessaSpacing.xs) {
        Text(words).foregroundStyle(WorkStyle.ink).lineLimit(1)
        if let since {
          TimelineView(.periodic(from: since, by: 1)) { clock in
            Text(ChatStep.words(for: clock.date.timeIntervalSince(since)))
              .monospacedDigit()
              .foregroundStyle(WorkStyle.faintInk)
              .fixedSize()
          }
          .accessibilityHidden(true)
        }
      }
      .font(StepsStyle.line)
      .padding(.horizontal, StepsStyle.lineInset)
      .frame(minHeight: StepsStyle.nowHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityHint("Shows each step")
  }
}

/// A row that opens what stands behind it. On a card its ground is a step lighter.
struct StepsOpenRow<Trailing: View>: View {
  let icon: NessaIconName
  let title: String
  var onCard = false
  let open: () -> Void
  @ViewBuilder let trailing: Trailing
  @Environment(\.dynamicTypeSize) private var textSize

  var body: some View {
    Button(action: open) {
      HStack(spacing: StepsStyle.titleGap) {
        NessaIcon(icon, size: WorkStyle.rowIcon).foregroundStyle(WorkStyle.quietInk)
        NessaNameAndEnd(gap: StepsStyle.titleGap) {
          Text(title).font(StepsStyle.lineStrong).foregroundStyle(WorkStyle.ink)
            .lineLimit(textSize.isAccessibilitySize ? 3 : 1)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
          trailing
        }
        NessaIcon(.chevronRight, size: StepsStyle.lineChevron)
          .foregroundStyle(WorkStyle.faintInk)
      }
      .padding(.leading, StepsStyle.rowLeading)
      .padding(.trailing, StepsStyle.rowTrailing)
      .padding(.vertical, NessaSpacing.xs)
      .frame(minHeight: StepsStyle.rowHeight)
      .background(
        onCard ? StepsStyle.cardRowFill : StepsStyle.cardFill,
        in: RoundedRectangle(cornerRadius: WorkStyle.cardRadius, style: .continuous)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(NessaPressStyle(scale: MessagesStyle.headerPressScale))
  }
}

/// The files a chat's work changed, in all.
struct ChangedFilesRow: View {
  let changes: ChangeList
  var onCard = false
  let open: () -> Void

  var body: some View {
    StepsOpenRow(
      icon: .diff, title: changes.count == 1 ? "1 file changed" : "\(changes.count) files changed",
      onCard: onCard, open: open
    ) {
      WorkCounts(additions: changes.additions, deletions: changes.deletions)
    }
  }
}
