import NessaDesignSystem
import SwiftUI

/// Every thread in one project, grouped by what needs attention (Waiting on you,
/// Pinned, Working, Threads), with search and a composer that starts a new thread.
struct ProjectThreadsView: View {
  var store: MessagesViewModel
  let channel: NessaChannel
  var gatewayEntry: GatewayEntryKey? = nil
  var dictation: DictationViewModel
  /// Hands back a first message whose chat couldn't be made.
  var outgoing: OutgoingMessagesViewModel
  let onOpen: (String) -> Void
  /// Starts a chat in this project with the composer's message; the caller opens it at once.
  let onStart: (HomeFirstMessage) -> Void
  /// How many of the project's tasks are active, and opening its task list; nil where the
  /// connected Mac offers no tasks.
  var tasks: (active: Int, action: () -> Void)? = nil
  @State private var searching = false
  @State private var query = ""
  @State private var collapsed: Set<SectionKind> = []
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private enum SectionKind: Hashable {
    case waiting, pinned, working, recent
    var title: String {
      switch self {
      case .waiting: "Waiting on you"
      case .pinned: "Pinned"
      case .working: "Working"
      case .recent: "Threads"
      }
    }
  }

  var body: some View {
    let chats = filtered(store.threads(in: channel))
    let grouped = group(chats)

    return List {
      Group {
        if searching {
          searchBar
            .padding(.top, NessaSpacing.xs)
            .padding(.bottom, NessaSpacing.xs)
        }

        if let tasks, !searching {
          ProjectTasksRow(active: tasks.active, action: tasks.action)
            .padding(.top, NessaSpacing.xs)
        }

        if chats.isEmpty {
          Text(query.isEmpty ? "No threads yet." : "No threads matching “\(query)”.")
            .font(MessagesStyle.body)
            .foregroundStyle(MessagesStyle.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, NessaSpacing.xl)
        } else {
          ForEach(grouped, id: \.kind) { section in
            sectionHeader(section.kind, count: section.items.count)
            if !collapsed.contains(section.kind) {
              ForEach(section.items) { conversation in
                threadRow(conversation, kind: section.kind)
                  .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button {
                      store.togglePin(conversation.id)
                    } label: {
                      Label(
                        store.isPinned(conversation.id) ? "Unpin" : "Pin",
                        systemImage: store.isPinned(conversation.id) ? "pin.slash" : "pin")
                    }
                    .tint(NessaColor.accent)
                    Button("Archive", systemImage: "archivebox") {
                      Task { await store.setArchived(true, conversationID: conversation.id) }
                    }
                    .tint(MessagesStyle.archiveAction)
                    .disabled(!store.connected)
                  }
              }
            }
          }
        }
      }
      .listRowInsets(
        EdgeInsets(
          top: 0, leading: MessagesStyle.horizontal, bottom: 0, trailing: MessagesStyle.horizontal)
      )
      .listRowSeparator(.hidden)
      .listRowBackground(Color.clear)
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .environment(\.defaultMinListRowHeight, 0)
    .contentMargins(.bottom, NessaSpacing.xl, for: .scrollContent)
    .scrollDismissesKeyboard(.interactively)
    .refreshable {
      guard store.connected else { return await store.reconnectLinked() }
      do { try await store.refreshList() } catch { store.error = error.localizedDescription }
    }
    .messagesScrollEdges()
    .messagesAmbientGround()
    .messagesBar(edge: .bottom) {
      ProjectComposerBar(
        store: store, channel: channel, gatewayEntry: gatewayEntry, dictation: dictation,
        outgoing: outgoing,
        placeholder: "Start a new thread in \(channel.name)", onStart: onStart)
    }
    .navigationTitle("Threads")
    .nessaInlineNavigationTitle()
    .toolbar {
      BarTitle("Threads")
      ToolbarItem(placement: .automatic) {
        Button {
          withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
            searching.toggle()
            if !searching { query = "" }
          }
        } label: {
          NessaIcon(.search, size: MessagesStyle.rowIcon)
            .foregroundStyle(searching ? NessaColor.accentInk : MessagesStyle.foreground)
        }
        .buttonStyle(.nessaPress)
        .accessibilityLabel(searching ? "Close search" : "Search threads")
      }
    }
  }

  private var searchBar: some View {
    HStack(spacing: NessaSpacing.xs) {
      NessaIcon(.search, size: MessagesStyle.rowIcon)
        .foregroundStyle(MessagesStyle.secondary)
      TextField("Search \(channel.name)", text: $query)
        .font(MessagesStyle.body)
        .foregroundStyle(MessagesStyle.foreground)
      if !query.isEmpty {
        Button { query = "" } label: {
          Image(systemName: "xmark.circle.fill")
            .font(MessagesStyle.smallIcon)
            .foregroundStyle(MessagesStyle.secondary)
        }
        .buttonStyle(.nessaPress)
        .accessibilityLabel("Clear search")
      }
    }
    .padding(.horizontal, NessaSpacing.sm)
    .frame(height: MessagesStyle.controlHeight)
    .nessaCard()
  }

  private func sectionHeader(_ kind: SectionKind, count: Int) -> some View {
    let isCollapsed = collapsed.contains(kind)
    return Button {
      withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
        if isCollapsed { collapsed.remove(kind) } else { collapsed.insert(kind) }
      }
    } label: {
      HStack(spacing: NessaSpacing.xs) {
        Text("\(kind.title) · \(count)")
          .font(MessagesStyle.sidebarSection)
          .foregroundStyle(MessagesStyle.secondary)
        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
          .font(MessagesStyle.smallIcon)
          .foregroundStyle(MessagesStyle.separator)
        Spacer()
      }
      .padding(.top, MessagesStyle.agentsSectionGap)
      .padding(.bottom, NessaSpacing.xs)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .accessibilityAddTraits(.isHeader)
  }

  private func threadRow(_ conversation: NessaConversation, kind: SectionKind) -> some View {
    let permission = kind == .waiting ? store.waitingPermission(in: conversation.id) : nil
    let status: ProjectThreadRow.Status =
      permission != nil ? .waiting : (conversation.running ? .working : .idle)
    let preview: String =
      if let permission {
        permission.title
      } else if conversation.running {
        "\(store.agentName(for: conversation.id)) is working…"
      } else {
        conversation.preview ?? "New thread"
      }

    return Button { onOpen(conversation.id) } label: {
      ProjectThreadRow(
        title: store.chatName(conversation.id),
        preview: preview,
        updatedAtMs: conversation.updatedAtMs,
        status: status,
        unread: store.unreadChats.contains(conversation.id)
      )
    }
    .buttonStyle(.nessaPress)
  }

  private func filtered(_ chats: [NessaConversation]) -> [NessaConversation] {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return chats }
    return chats.filter { conversation in
      let title = store.chatName(conversation.id)
      let preview = conversation.preview ?? ""
      return title.localizedCaseInsensitiveContains(trimmed)
        || preview.localizedCaseInsensitiveContains(trimmed)
    }
  }

  private func group(_ chats: [NessaConversation]) -> [(kind: SectionKind, items: [NessaConversation])] {
    var waiting: [NessaConversation] = []
    var pinned: [NessaConversation] = []
    var working: [NessaConversation] = []
    var recent: [NessaConversation] = []

    for chat in chats {
      if store.waitingPermission(in: chat.id) != nil {
        waiting.append(chat)
      } else if store.isPinned(chat.id) {
        pinned.append(chat)
      } else if chat.running {
        working.append(chat)
      } else {
        recent.append(chat)
      }
    }

    var sections: [(SectionKind, [NessaConversation])] = []
    if !waiting.isEmpty { sections.append((.waiting, waiting)) }
    if !pinned.isEmpty { sections.append((.pinned, pinned)) }
    if !working.isEmpty { sections.append((.working, working)) }
    if !recent.isEmpty { sections.append((.recent, recent)) }
    return sections
  }
}
