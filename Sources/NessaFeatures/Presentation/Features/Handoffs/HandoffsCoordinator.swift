import Foundation
import SwiftUI

/// Coordinator that loads handoffs via ``HandoffsGateway`` and projects
/// ``HandoffsValues`` into ``HandoffsScreen``.
struct HandoffsCoordinator: View {
  let gateway: any HandoffsGateway
  let isChatInProject: (String) -> Bool
  var selectedHandoffID: String? = nil
  let onOpenHandoff: (Handoff) -> Void

  @State private var list = HandoffList(items: [])
  @State private var isLoading = false

  var body: some View {
    let nowMs = Date().timeIntervalSince1970 * 1000
    let partitioned = list.shown(where: isChatInProject)
    let byID = Dictionary(uniqueKeysWithValues: list.items.map { ($0.id, $0) })

    let values = HandoffsValues(
      received: partitioned.received.map {
        HandoffRowValue.from($0, nowMs: nowMs, isSelected: $0.id == selectedHandoffID)
      },
      sent: partitioned.sent.map {
        HandoffRowValue.from($0, nowMs: nowMs, isSelected: $0.id == selectedHandoffID)
      },
      isLoading: isLoading,
      trouble: list.trouble
    )
    let actions = HandoffsActions(
      openHandoff: { id in
        if let handoff = byID[id] {
          onOpenHandoff(handoff)
        }
      },
      refresh: { await loadHandoffs() }
    )

    HandoffsScreen(values: values, actions: actions)
      .task {
        await loadHandoffs()
        for await _ in await gateway.changes() {
          await loadHandoffs()
        }
      }
  }

  private func loadHandoffs() async {
    isLoading = true
    defer { isLoading = false }
    do {
      list = try await gateway.handoffs()
    } catch {
      list = HandoffList(items: list.items, trouble: error.localizedDescription)
    }
  }
}
