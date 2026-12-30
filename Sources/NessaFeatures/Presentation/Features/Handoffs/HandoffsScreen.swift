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
      } else if values.isEmpty {
        NessaEmptyPlace(
          icon: .handoff,
          title: "No handoffs",
          subtitle: values.trouble ?? "Chats handed between people will appear here."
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
          .padding(.top, NessaSpacing.xs)
          .padding(.bottom, NessaSpacing.xl)
        }
        .refreshable {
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
        detail: "\(row.person) · \(row.stageLabel)",
        isSelected: row.isSelected
      ) {
        NessaIcon(.handoff, size: 20)
          .foregroundStyle(NessaColor.ink)
          .frame(width: metrics.avatarSize, height: metrics.avatarSize)
          .background(NessaColor.control, in: Circle())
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
        stageLabel: "Waiting for your answer",
        note: "Reproduces on iOS 18 simulator after reconnect.",
        age: "5m",
        isOffer: true,
        isSelected: true
      )
    ],
    sent: [
      HandoffRowValue(
        id: "h-2",
        title: "Release notes draft",
        person: "Sam",
        stageLabel: "With Sam",
        age: "2h",
        wish: .takeBack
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
