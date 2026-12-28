import NessaDesignSystem
import SwiftUI

/// Every thread in one project, grouped by what needs attention (Waiting on you,
/// Pinned, Working, Threads), with search and a composer that starts a new thread. Icons at the
/// top switch to the project's other pages.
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
  /// The project's computer and its ports, for the pages after Chats and Tasks.
  let work: WorkContext
  /// The project's tasks for the Tasks page; nil where its computer offers no tasks, and then
  /// there is no Tasks page.
  var tasks: TasksTab? = nil
  /// The chosen tab, kept by the navigation owner so it knows when tasks are on screen.
  @Binding var tab: ProjectPageTab
  /// The chat, and the task, open beside the page on an opened Duo.
  var shownChat: String? = nil
  var shownTask: GatewayItemID? = nil
  @State private var searching = false
  @State private var query = ""
  @State private var collapsed: Set<SectionKind> = []
  /// Pages shown once, which stay alive with what they read; the others aren't made yet.
  @State private var opened: Set<ProjectPageTab> = []
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dismiss) private var dismiss
  @Environment(\.workColumn) private var column

  private enum SectionKind: Hashable {
    case waiting, pinned, working, recent
    var title: String {
      switch self {
      case .waiting: "Waiting on you"
      case .pinned: "Pinned"
      case .working: "Working"
      case .recent: "Chats"
      }
    }
  }

  var body: some View {
    let repository = GitHubReads.Project(gateway: work.gateway, id: channel.channelId)
    let tabs = ProjectPageTab.tabs(
      tasksAvailable: tasks != nil, work: work.work,
      linked: GitHubReads.shared.linked(repository))
    let shown = ProjectPageTab.shown(tab, of: tabs)
    let title = channel.name

    // On iOS, TabView(.page) gives native 120fps interactive horizontal paging between
    // the project's pages while keeping each one's state alive. On the leftmost
    // tab (Threads), swiping right from anywhere returns to the project coordinator chat.
    Group {
      #if os(iOS)
        TabView(selection: Binding(
          get: { shown },
          set: { next in
            if tab != next { tab = next }
          }
        )) {
          ForEach(tabs, id: \.self) { tab in
            page(tab, active: tab == shown).tag(tab)
          }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .simultaneousGesture(
          DragGesture(minimumDistance: 24, coordinateSpace: .local)
            .onEnded { value in
              guard shown == .threads else { return }
              // Leave the very leading edge to NavigationStack's native interactive pop.
              guard value.startLocation.x >= NessaDrawerStyle.edgeGrab else { return }
              let dx = value.translation.width
              let dy = value.translation.height
              guard dx > 0, abs(dx) > abs(dy) * 1.4 else { return }
              let predicted = value.predictedEndTranslation.width
              guard dx >= NessaEdgePullStyle.threshold || predicted >= NessaEdgePullStyle.flickDistance else {
                return
              }
              dismiss()
            }
        )
      #else
        ZStack {
          ForEach(tabs, id: \.self) { tab in
            page(tab, active: tab == shown).hiddenTab(tab != shown)
          }
        }
      #endif
    }
    .onChange(of: shown, initial: true) { _, shown in opened.insert(shown) }
    .task(id: store.connected) {
      guard store.connected, work.work.github != nil, let files = work.work.files else { return }
      _ = try? await GitHubReads.shared.readRepository(of: repository, from: files)
    }
    .nessaDismissesKeyboard(onChangeOf: shown)
    .messagesAmbientGround()
    .messagesBar(edge: .top) {
      NessaIconTabs(
        tabs.map { NessaIconTabs.Item(id: $0, icon: $0.icon, title: $0.title) },
        selection: $tab
      )
      .messagesHeaderGrain()
      .accessibilityElement(children: .contain)
      .accessibilityLabel("\(channel.name) pages")
    }
    .navigationTitle(title)
    .nessaInlineNavigationTitle()
    .toolbar { BarTitle(title) }
  }

  /// One of the project's pages, made when it is first shown.
  @ViewBuilder private func page(_ tab: ProjectPageTab, active: Bool) -> some View {
    if tab == .threads {
      threadsList(active: active)
    } else if active || opened.contains(tab) {
      let context = ProjectPageContext(place: work, project: channel, active: active)
      Group {
        switch tab {
        case .threads: EmptyView()
        case .tasks:
          if let tasks {
            TasksView(
              gateways: tasks.gateways, project: tasks.project, embedded: true,
              active: active, shown: shownTask, onOpen: tasks.onOpen)
          }
        case .files: FilesPage(context: context)
        case .github: GitHubPage(context: context)
        case .artifacts: ArtifactsPage(context: context)
        case .terminals: TerminalsPage(context: context)
        case .browser: BrowserPage(context: context)
        case .handoffs: HandoffsPage(context: context)
        }
      }
      .contentMargins(.top, tab == .tasks ? 0 : NessaSpacing.sm, for: .scrollContent)
      // The last row ends clear of the fade.
      .contentMargins(.bottom, NessaSpacing.xl, for: .scrollContent)
      // The pager cuts its pages at the safe area, and in a column no tab bar stands there. The
      // browser's address field has its own ground.
      .messagesFootFade(column != .alone && tab != .browser)
    } else {
      Color.clear
    }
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
          Text(query.isEmpty ? "No chats yet." : "No chats matching “\(query)”.")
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
                  // Held, not swiped: a sideways swipe on this page moves between its tabs.
                  .contextMenu {
                    Button {
                      store.togglePin(conversation.id)
                    } label: {
                      Label(
                        store.isPinned(conversation.id) ? "Unpin" : "Pin",
                        systemImage: store.isPinned(conversation.id) ? "pin.slash" : "pin")
                    }
                    Button("Archive", systemImage: "archivebox") {
                      Task { await store.setArchived(true, conversationID: conversation.id) }
                    }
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
    .messagesFooterGrain()
    .messagesBar(edge: .bottom) {
      ProjectComposerBar(
        store: store, channel: channel, gatewayEntry: gatewayEntry, dictation: dictation,
        outgoing: outgoing,
        placeholder: "New chat", onStart: onStart)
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
          .accessibilityLabel(searching ? "Close search" : "Search chats")
        }
        if work.work.starting != nil {
          ToolbarItem(placement: .automatic) {
            Button { work.open(.newChat(project: channel.channelId)) } label: {
              NessaIcon(.compose, size: MessagesStyle.rowIcon)
                .foregroundStyle(MessagesStyle.foreground)
            }
            .buttonStyle(.nessaPress)
            .accessibilityLabel("New chat")
          }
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
    .frame(minHeight: MessagesStyle.controlHeight)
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
      kind == .waiting ? .waiting : (conversation.running ? .working : .idle)
    let preview: String =
      if let permission {
        permission.headline
      } else if conversation.running {
        "\(store.agentName(for: conversation.id)) is working…"
      } else {
        conversation.preview ?? "New chat"
      }

    return Button { onOpen(conversation.id) } label: {
      ProjectThreadRow(
        title: store.chatName(conversation.id),
        preview: preview,
        updatedAtMs: conversation.updatedAtMs,
        status: status,
        unread: store.unreadChats.contains(conversation.id),
        chosen: conversation.id == shownChat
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
      if store.waits(in: chat.id) {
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
