import NessaDesignSystem
import SwiftUI

/// Handoff detail screen showing metadata, handoff note, and Accept / Decline (`NessaButtonPair`)
/// or follow-up wish action. Has no `.preferredColorScheme(.dark)` override.
///
/// Renders `NessaEmptyPlace("Open a handoff")` when `values` is `nil` (on Duo before selection).
struct HandoffDetailScreen: View {
  @Environment(\.nessaMetrics) private var metrics

  let values: HandoffDetailValues?
  let actions: HandoffDetailActions

  var body: some View {
    if let values {
      NessaScreenFrame(
        values.title,
        detail: "\(values.directionLabel) \(values.person)",
        back: actions.back
      ) {
        ScrollView {
          VStack(alignment: .leading, spacing: metrics.groupGap) {
            NessaPropertyList(items: propertyItems(for: values))

            if let note = values.note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
              VStack(alignment: .leading, spacing: NessaSpacing.xs) {
                NessaGroupTitle("Note")
                NessaCard {
                  Text(note)
                    .nessaFont(.text)
                    .foregroundStyle(NessaColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                }
              }
            }

            if let statusMessage = values.statusMessage, !statusMessage.isEmpty {
              NessaCard {
                Text(statusMessage)
                  .nessaFont(.secondLine)
                  .foregroundStyle(NessaColor.quietInk)
              }
            }
          }
          .padding(.horizontal, metrics.detailMargin)
          .padding(.top, NessaSpacing.xs)
          .padding(.bottom, NessaSpacing.xl)
        }
      } foot: {
        footerActions(for: values)
      }
    } else {
      NessaEmptyPlace(
        icon: .handoff,
        title: "Open a handoff",
        subtitle: "Select a handoff from the list to inspect its note and context."
      )
      .background(NessaColor.ground)
    }
  }

  private func propertyItems(for values: HandoffDetailValues) -> [NessaPropertyItem] {
    var items = [
      NessaPropertyItem(id: "person", label: values.directionLabel, value: values.person),
      NessaPropertyItem(id: "stage", label: "Status", value: values.stageLabel),
    ]
    if let sizeLabel = values.sizeLabel {
      items.append(NessaPropertyItem(id: "size", label: "Bundle", value: sizeLabel))
    }
    if let age = values.age {
      items.append(NessaPropertyItem(id: "age", label: "Updated", value: age))
    }
    return items
  }

  @ViewBuilder
  private func footerActions(for values: HandoffDetailValues) -> some View {
    if values.canAcceptOrDecline {
      NessaButtonPair {
        NessaMainButton("Decline", variant: .quiet, action: actions.decline)
          .disabled(values.isBusy)
      } second: {
        NessaMainButton(
          values.isBusy ? "Accepting…" : "Accept",
          variant: .primary,
          action: actions.accept
        )
        .disabled(values.isBusy)
      }
      .padding(.horizontal, metrics.detailMargin)
      .padding(.vertical, NessaSpacing.sm)
      .background(NessaColor.ground)
    } else if let wish = values.wish, let title = values.primaryActionTitle {
      NessaMainButton(title, variant: .quiet) {
        actions.performWish(wish)
      }
      .disabled(values.isBusy)
      .padding(.horizontal, metrics.detailMargin)
      .padding(.vertical, NessaSpacing.sm)
      .background(NessaColor.ground)
    }
  }
}

// MARK: - Previews

#if DEBUG
private enum HandoffDetailPreviewFixtures {
  static let offer = HandoffDetailValues(
    id: "h-1",
    title: "Investigate flaky sync test",
    person: "Alex",
    directionLabel: "From",
    stageLabel: "Waiting for your answer",
    note: "Includes the failing log trace and the latest worktree patch.",
    sizeLabel: "48 KB",
    age: "5m",
    canAcceptOrDecline: true
  )
}

#Preview("HandoffDetail — Offer (Dark)") {
  HandoffDetailScreen(values: HandoffDetailPreviewFixtures.offer, actions: HandoffDetailActions(back: {}))
    .preferredColorScheme(.dark)
}

#Preview("HandoffDetail — Offer (Light)") {
  HandoffDetailScreen(values: HandoffDetailPreviewFixtures.offer, actions: HandoffDetailActions(back: {}))
    .preferredColorScheme(.light)
}

#Preview("HandoffDetail — Empty Duo") {
  HandoffDetailScreen(values: nil, actions: HandoffDetailActions())
    .preferredColorScheme(.dark)
}
#endif
