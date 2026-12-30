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

/// Coordinator that wires Accept, Decline, and wish actions for a single ``Handoff``.
struct HandoffDetailCoordinator: View {
  let gateway: any HandoffsGateway
  let handoff: Handoff?
  let projectID: String?
  var onBack: (() -> Void)? = nil
  let onAcceptedChat: (String) -> Void

  @State private var isBusy = false
  @State private var statusMessage: String?

  var body: some View {
    let nowMs = Date().timeIntervalSince1970 * 1000
    let values = handoff.map {
      HandoffDetailValues.from($0, nowMs: nowMs, isBusy: isBusy, statusMessage: statusMessage)
    }
    let actions = HandoffDetailActions(
      back: onBack,
      accept: { Task { await accept() } },
      decline: { Task { await decline() } },
      performWish: { wish in Task { await end(by: wish) } }
    )

    HandoffDetailScreen(values: values, actions: actions)
  }

  private func accept() async {
    guard let handoff, !isBusy else { return }
    isBusy = true
    statusMessage = nil
    defer { isBusy = false }
    do {
      let outcome = try await gateway.accept(handoff.id, into: projectID)
      if let chat = outcome.chat {
        onAcceptedChat(chat)
      } else if let stays = outcome.stays {
        statusMessage = stays
      }
    } catch {
      statusMessage = error.localizedDescription
    }
  }

  private func decline() async {
    guard let handoff, !isBusy else { return }
    isBusy = true
    statusMessage = nil
    defer { isBusy = false }
    do {
      let outcome = try await gateway.decline(handoff.id)
      statusMessage = outcome.stays ?? "Declined"
    } catch {
      statusMessage = error.localizedDescription
    }
  }

  private func end(by wish: HandoffWish) async {
    guard let handoff, let chat = handoff.chat, !isBusy else { return }
    isBusy = true
    statusMessage = nil
    defer { isBusy = false }
    do {
      let outcome = try await gateway.end(chat: chat, by: wish)
      statusMessage = outcome.stays
    } catch {
      statusMessage = error.localizedDescription
    }
  }
}
