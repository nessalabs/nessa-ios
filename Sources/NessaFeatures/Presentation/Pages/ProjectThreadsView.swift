import NessaDesignSystem
import SwiftUI

/// Every thread in one project, grouped by what needs attention (Waiting on you,
/// Pinned, Working, Threads), with search and a composer that starts a new thread. Pills at the
/// top switch to the project's tasks inline (where its computer offers tasks) and to the
/// artifacts its chats made.
struct ProjectThreadsView: View {
  /// What the Tasks tab shows: one gateway-qualified project's tasks, and opening one.
  struct TasksTab {
    var gateways: GatewaysViewModel
    let project: GatewayItemID
    let onOpen: (GatewayItemID) -> Void
  }

  var store: MessagesViewModel
  let channel: NessaChannel
  var gatewayEntry: GatewayEntryKey? = nil
  var dictation: DictationViewModel
  /// Hands back a first message whose chat couldn't be made.
  var outgoing: OutgoingMessagesViewModel
  let onOpen: (String) -> Void
  /// Starts a chat in this project with the composer's message; the caller opens it at once.
  let onStart: (HomeFirstMessage) -> Void
  /// The project's tasks for the Tasks pill; nil where its computer offers no tasks, and then
  /// there is no Tasks pill.
  var tasks: TasksTab? = nil
  /// The chosen tab, kept by the navigation owner so it knows when tasks are on screen.
  @Binding var tab: ProjectPageTab
  @State private var searching = false
  @State private var query = ""
  @State private var collapsed: Set<SectionKind> = []
  /// The Artifacts pill was shown once, so its page stays alive with what it read.
  @State private var artifactsOpened = false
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
    let tabs = ProjectPageTab.tabs(tasksAvailable: tasks != nil)
    let shown = ProjectPageTab.shown(tab, tasksAvailable: tasks != nil)
    // The pills make the page the project's, so it carries the project's name.
    let title = channel.name

    // Every page stays alive once opened, the others out of sight, so each keeps its scroll,
    // search and filters across switches. Following the task feed is decided by the chosen
    // pill, not by the hidden list being alive. Artifacts read nothing until first shown.
    ZStack {
      threadsList(active: shown == .threads)
        .hiddenTab(shown != .threads)
      if let tasks {
        TasksView(
          gateways: tasks.gateways, project: tasks.project, embedded: true,
          active: shown == .tasks, onOpen: tasks.onOpen)
        .hiddenTab(shown != .tasks)
      }
      if artifactsOpened || shown == .artifacts {
        ProjectArtifactsView(
          store: store, channel: channel, active: shown == .artifacts, onOpenChat: onOpen)
        // A store swapped under the page starts the list again on the new one.
        .id(ObjectIdentifier(store))
        .hiddenTab(shown != .artifacts)
        .onAppear { artifactsOpened = true }
      }
    }
    .nessaDismissesKeyboard(onChangeOf: shown)
    .messagesBar(edge: .top) {
      NessaPillTabs(
        tabs.map { NessaPillTabs.Item(id: $0, title: $0.title, count: count(for: $0)) },
        selection: $tab
      )
      .padding(.horizontal, MessagesStyle.horizontal)
      .padding(.vertical, NessaSpacing.xs)
      .messagesHeaderGrain()
      .accessibilityElement(children: .contain)
      .accessibilityLabel("\(channel.name) pages")
    }
    .navigationTitle(title)
    .nessaInlineNavigationTitle()
    .toolbar { BarTitle(title) }
  }

  /// The quiet count on a pill: the project's active tasks on Tasks, nothing elsewhere.
  private func count(for tab: ProjectPageTab) -> Int? {
    guard tab == .tasks, let tasks else { return nil }
    return tasks.gateways.tasks.counts(
      projectID: tasks.project.raw, filter: .one(tasks.project.gateway))[.active]
  }

  private func threadsList(active: Bool) -> some View {
    let chats = filtered(store.threads(in: channel))
    let grouped = group(chats)

    return List {
      Group {
        if searching {
          searchBar
            .padding(.top, NessaSpacing.xs)
            .padding(.bottom, NessaSpacing.xs)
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
    .toolbar {
      if active {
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

extension View {
  /// A tab kept alive out of sight: not drawn, not touched, not read aloud.
  fileprivate func hiddenTab(_ hidden: Bool) -> some View {
    opacity(hidden ? 0 : 1)
      .allowsHitTesting(!hidden)
      .accessibilityHidden(hidden)
  }
}
