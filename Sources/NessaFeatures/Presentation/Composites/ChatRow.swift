import NessaDesignSystem
import SwiftUI

/// One chat of a list: its agent, what it is about and since when. Tapping opens it; holding it
/// offers what else can be done with it.
struct ChatRow: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(ChatMenus.self) private var menus: ChatMenus?

  let chat: TodayChatRowValue
  /// Smaller, under the project it belongs to.
  var nested = false
  /// A project's coordinator stays with its project.
  var removable = true
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      NessaListRow(title: chat.title, detail: chat.detail, isSelected: chat.isSelected) {
        NessaAgentAvatar(
          agent: chat.agent, size: nested ? metrics.stackedAvatarSize : nil,
          progress: chat.state.progressMode, badge: chat.state.badge)
      } trailing: {
        NessaCountLabel(chat.age)
      }
    }
    .buttonStyle(.nessaPress)
    .contextMenu {
      if removable, let menus {
        ForEach(ChatRemoval.Action.allCases, id: \.self) { action in
          let ask = ChatRemoval(id: chat.id, action: action)
          Button(ask.verb, systemImage: ask.symbol, role: ask.role) { menus.ask(ask) }
            .disabled(!ask.possible(in: menus.gateways))
        }
      }
    }
  }
}

/// A chat about to be archived or deleted, and what the person is asked first.
struct ChatRemoval: Equatable {
  /// Archived chats come back from Settings, under Archived chats.
  enum Action: CaseIterable { case archive, delete }
  let id: GatewayItemID
  let action: Action

  var verb: String { action == .delete ? "Delete" : "Archive" }
  var symbol: String { action == .delete ? "trash" : "archivebox" }
  var role: ButtonRole? { action == .delete ? .destructive : nil }
  var title: String { "\(verb) this chat?" }

  @MainActor func possible(in gateways: GatewaysViewModel) -> Bool {
    switch action {
    case .delete: gateways.canDelete(id)
    case .archive: gateways.canArchive(id)
    }
  }
}

/// Archiving and deleting chats from any list: one question at a time, asked over the whole app.
@MainActor @Observable final class ChatMenus {
  let gateways: GatewaysViewModel
  /// Closes the chat where it is open.
  @ObservationIgnored private let onGone: (GatewayItemID) -> Void
  var asking: ChatRemoval?

  init(gateways: GatewaysViewModel, onGone: @escaping (GatewayItemID) -> Void) {
    self.gateways = gateways
    self.onGone = onGone
  }

  /// Asked once the menu that asked has begun closing: presented in the same update, the alert
  /// could be dropped.
  func ask(_ removal: ChatRemoval) { Task { asking = removal } }

  func perform(_ removal: ChatRemoval) async {
    guard removal.possible(in: gateways) else { return }
    onGone(removal.id)
    switch removal.action {
    case .delete: await gateways.deleteConversation(removal.id)
    case .archive: await gateways.setArchived(true, conversationID: removal.id)
    }
  }
}

extension View {
  /// Asks before a chat is archived or deleted. The question goes once its computer drops, since
  /// nothing could be done then.
  func chatRemovalAlert(
    _ asking: Binding<ChatRemoval?>, in gateways: GatewaysViewModel,
    perform: @escaping (ChatRemoval) -> Void
  ) -> some View {
    let possible = asking.wrappedValue?.possible(in: gateways) ?? true
    return onChange(of: possible) { _, possible in if !possible { asking.wrappedValue = nil } }
      .alert(
        asking.wrappedValue?.title ?? "",
        isPresented: Binding(
          get: { asking.wrappedValue != nil }, set: { if !$0 { asking.wrappedValue = nil } }),
        presenting: asking.wrappedValue
      ) { ask in
        Button(ask.verb, role: ask.role) { perform(ask) }
          .disabled(!ask.possible(in: gateways))
        Button("Cancel", role: .cancel) {}
      } message: { ask in
        if ask.action == .delete { Text("This can't be undone.") }
      }
  }
}
