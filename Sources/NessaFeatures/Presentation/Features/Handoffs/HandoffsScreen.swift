import NessaDesignSystem
import SwiftUI

/// List of received and sent chat handoffs using `NessaFoldingGroup` and `NessaListRow`.
///
/// Pure drawing view: takes only ``HandoffsValues`` and ``HandoffsActions``.
struct HandoffsScreen: View {
  @Environment(\.nessaMetrics) private var metrics

  let values: HandoffsValues
  let actions: HandoffsActions

  var body: some View {
    NessaScreenFrame("Handoffs") {
      if values.isLoading && values.isEmpty {
        ProgressView()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if values.isEmpty, let trouble = values.trouble, !trouble.isEmpty {
        NessaEmptyPlace(
          icon: .handoff, title: "Couldn’t read handoffs", subtitle: trouble,
          actionTitle: "Try again", action: { Task { await actions.refresh() } })
      } else if values.isEmpty {
        NessaEmptyPlace(
          icon: .handoff,
          title: "No handoffs",
          subtitle: "Chats handed between people will appear here.",
          refresh: actions.refresh
        )
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: metrics.groupGap) {
            if let trouble = values.trouble, !trouble.isEmpty {
              NessaCard {
                Text(trouble)
                  .nessaFont(.secondLine)
                  .foregroundStyle(NessaColor.quietInk)
              }
            }

            if !values.received.isEmpty {
              NessaFoldingGroup(title: "Received", items: values.received, isFoldable: true) { row in
                handoffButton(row)
              }
            }

            if !values.sent.isEmpty {
              NessaFoldingGroup(title: "Sent", items: values.sent, isFoldable: true) { row in
                handoffButton(row)
              }
            }
          }
          .padding(.horizontal, metrics.pageMargin)
          .padding(.top, NessaSpacing.md)
          .padding(.bottom, NessaSpacing.xl)
        }
        .nessaPullToRefresh {
          await actions.refresh()
        }
      }
    }
  }

  private func handoffButton(_ row: HandoffRowValue) -> some View {
    Button {
      actions.openHandoff(row.id)
    } label: {
      NessaListRow(
        title: row.title,
        detail: row.detail,
        isSelected: row.isSelected
      ) {
        PersonDisc(row.person, size: metrics.avatarSize)
      } trailing: {
        if let age = row.age {
          NessaCountLabel(age)
        }
      }
    }
    .buttonStyle(.nessaPress)
  }
}

// MARK: - Previews

#if DEBUG
private enum HandoffsPreviewFixtures {
  static let sample = HandoffsValues(
    received: [
      HandoffRowValue(
        id: "h-1",
        title: "Investigate flaky sync test",
        person: "Alex",
        detail: "Alex, 1.2 MB",
        age: "5m",
        isSelected: true
      )
    ],
    sent: [
      HandoffRowValue(
        id: "h-2",
        title: "Release notes draft",
        person: "Sam",
        detail: "Sam has it now",
        age: "2h"
      )
    ]
  )
}

#Preview("Handoffs — Dark") {
  HandoffsScreen(values: HandoffsPreviewFixtures.sample, actions: HandoffsActions())
    .preferredColorScheme(.dark)
}

#Preview("Handoffs — Light") {
  HandoffsScreen(values: HandoffsPreviewFixtures.sample, actions: HandoffsActions())
    .preferredColorScheme(.light)
}

#Preview("Handoffs — Empty") {
  HandoffsScreen(values: HandoffsValues(), actions: HandoffsActions())
    .preferredColorScheme(.dark)
}
#endif
