import NessaDesignSystem
import SwiftUI

struct PendingCommandActions: View {
  let command: PreparedConversationCommand
  var store: MessagesViewModel
  var onCreated: (String) -> Void = { _ in }
  private var title: String {
    if case .create = command { return "Pending chat" }
    return "Pending message"
  }
  var body: some View {
    HStack(spacing: NessaSpacing.sm) {
      Image(systemName: "clock").foregroundStyle(MessagesStyle.secondary)
      Text(title).font(MessagesStyle.caption)
      Spacer()
      if store.checkingCommands.contains(command.requestID) { ProgressView() }
      // Borderless, so in a List row each button takes only its own taps.
      Button("Check") { recover(retry: false) }.buttonStyle(.borderless)
      Button("Retry") { recover(retry: true) }.buttonStyle(.borderless)
    }.font(MessagesStyle.caption).foregroundStyle(MessagesStyle.foreground)
      .padding(.horizontal, MessagesStyle.horizontal).padding(.vertical, NessaSpacing.sm)
      .disabled(!store.connected || store.checkingCommands.contains(command.requestID))
  }
  private func recover(retry: Bool) {
    Task {
      if let id = await store.recoverCommand(command.requestID, retry: retry) { onCreated(id) }
    }
  }
}
struct PhoneDeliveryRow: View {
  let delivery: PhoneOutboxView
  var store: MessagesViewModel
  var body: some View {
    HStack(spacing: NessaSpacing.sm) {
      Image(systemName: "clock").foregroundStyle(MessagesStyle.secondary)
      Text(title).font(MessagesStyle.caption).lineLimit(2)
      Spacer()
      if delivery.outcome.admitsRetry {
        Button("Retry") { Task { await store.retryPhoneDelivery(delivery.commandID) } }
          .disabled(!store.connected || store.accessRevoked)
      }
    }.font(MessagesStyle.caption).foregroundStyle(MessagesStyle.foreground)
      .padding(.horizontal, MessagesStyle.horizontal).padding(.vertical, NessaSpacing.sm)
  }
  private var title: String {
    switch delivery.outcome {
    case .unknown: "Delivery not confirmed"
    case .failed: "Message not sent"
    default: "Message"
    }
  }
}
/// Chats made here that no computer has taken yet, each to check or send again.
struct UndeliveredChats: View {
  let gateways: GatewaysViewModel
  let onOpen: (GatewayItemID) -> Void

  static func any(in gateways: GatewaysViewModel) -> Bool {
    gateways.filteredActiveEntries.contains {
      $0.store.pendingLoadError != nil || !$0.store.pendingCreations.isEmpty
    }
  }

  var body: some View {
    ForEach(gateways.filteredActiveEntries, id: \.gatewayID) { entry in
      if entry.store.pendingLoadError != nil {
        PendingDeliveryUnavailable(store: entry.store)
      }
      ForEach(entry.store.pendingCreations, id: \.requestID) { command in
        PendingCommandActions(command: command, store: entry.store) { createdID in
          onOpen(GatewayItemID(gateway: entry.gatewayID, raw: createdID))
        }
      }
    }
  }
}

struct PendingDeliveryUnavailable: View {
  var store: MessagesViewModel
  var body: some View {
    HStack {
      Text("Pending deliveries unavailable").font(MessagesStyle.caption)
        .foregroundStyle(MessagesStyle.secondary)
      Spacer()
      Button("Reconnect") { Task { await store.reconnectDeliveryState() } }
        .font(MessagesStyle.caption)
    }.padding(.horizontal, MessagesStyle.horizontal).padding(.vertical, NessaSpacing.sm)
  }
}
