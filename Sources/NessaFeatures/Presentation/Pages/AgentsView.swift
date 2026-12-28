import NessaDesignSystem
import SwiftUI

/// Every agent at a glance, as the desktop's Agents overview shows them: what needs the
/// person first, then what is working, what finished, and the rest. A chip narrows the list
/// to one group. A swipe on a chat archives or deletes it, each asked in an alert first.
struct AgentsView: View {
  var gateways: GatewaysViewModel
  let onOpen: (GatewayItemID) -> Void
  /// Opens what an agent wrote around its question.
  let onRead: (GatewayItemID) -> Void
  /// What is open beside the list on an opened Duo; a question is answered there, so its card
  /// here only names it.
  var shown: GatewayItemID? = nil
  @State private var group: AgentsGroup?
  /// A Delete or Archive waiting on the system's alert.
  @State private var asking: ChatRemoval?
  /// Chats being deleted or archived. Their rows first fade out where they stand (`fading`),
  /// then leave the list on the layout spring (`leaving`), so the rows below close the gap
  /// through empty space rather than through fading text. The store's own change lands
  /// later, outside any animation, once there is nothing left to see go.
  @State private var fading: Set<GatewayItemID> = []
  @State private var leaving: Set<GatewayItemID> = []
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let glance = gateways.agentsGlance
    let entries = gateways.filteredActiveEntries
    let showMacLabel = gateways.showsComputerLabels
    // A row on its way out no longer counts, so a chip never reads one chat it can't show.
    let counts = Dictionary(
      uniqueKeysWithValues: AgentsGroup.allCases.map { group in
        (group, glance.ids(group).filter { !leaving.contains($0) }.count)
      })
    // A chosen group that has emptied (its last review answered) shows everything again,
    // rather than an empty screen with no chip chosen; the choice itself is cleared below,
    // so a new review does not narrow the list back by itself.
    let showing = group.flatMap { counts[$0, default: 0] > 0 ? $0 : nil }
    // A List, not a stack, for its swipe actions. It carries no implicit animation of its
    // own: an `.animation` on a List mixes into the collection view's row updates, so every
    // change it should animate goes through `withAnimation`.
    List {
      Group {
        chips(counts, showing: showing)
        ForEach(entries, id: \.gatewayID) { entry in
          if entry.store.pendingLoadError != nil {
            PendingDeliveryUnavailable(store: entry.store)
          }
          ForEach(entry.store.pendingCreations, id: \.requestID) { command in
            PendingCommandActions(command: command, store: entry.store) { createdID in
              onOpen(GatewayItemID(gateway: entry.gatewayID, raw: createdID))
            }
          }
        }
        ForEach(AgentsGroup.allCases, id: \.self) { group in
          let ids = glance.ids(group).filter { !leaving.contains($0) }
          if !ids.isEmpty && (showing == nil || showing == group) {
            Text(group.title).font(MessagesStyle.sidebarSection)
              .foregroundStyle(MessagesStyle.secondary)
              .padding(.horizontal, MessagesStyle.horizontal)
              .padding(.top, MessagesStyle.agentsSectionGap).padding(.bottom, NessaSpacing.xs)
              .accessibilityAddTraits(.isHeader)
            ForEach(ids, id: \.self) { id in
              if let owner = gateways.store(for: id.gateway) {
                let macLabel = showMacLabel ? gateways.label(for: id.gateway) : nil
                Group {
                  if group == .needsYou, let permission = owner.waitingPermission(in: id.raw) {
                    if shown != nil {
                      waiting(id, permission: permission, owner: owner, macLabel: macLabel)
                    } else {
                      approval(id, permission: permission, owner: owner, macLabel: macLabel)
                    }
                  } else {
                    row(id, group: group, owner: owner, macLabel: macLabel)
                  }
                }
                .opacity(fading.contains(id) ? 0 : 1)
                // A row leaving collapses inside its own bounds, so its text never slides over
                // the row moving up into its place.
                .mask { Rectangle() }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                  removals(id)
                }
              }
            }
          }
        }
        if entries.contains(where: { !$0.store.listComplete }) {
          Text("Some conversations could not be listed.").font(MessagesStyle.caption)
            .foregroundStyle(MessagesStyle.secondary)
            .padding(.horizontal, MessagesStyle.horizontal).padding(.top, NessaSpacing.md)
        }
      }
      .listRowInsets(EdgeInsets())
      .listRowSeparator(.hidden)
      .listRowBackground(Color.clear)
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .environment(\.defaultMinListRowHeight, 0)
    .contentMargins(.bottom, NessaSpacing.xl, for: .scrollContent)
    .onChange(of: showing) { _, now in if now == nil { group = nil } }
    .refreshable {
      await gateways.refreshAll()
    }
    // A question about a chat goes with the Mac that holds it: once that Mac drops, nothing
    // it asked can be done, whichever Mac is current.
    .onChange(of: askingPossible) { _, possible in if !possible { asking = nil } }
    // An alert, centred with its own Cancel: a confirmation dialog on iOS 26 is a popover
    // anchored to the list, pointing at none of the rows that asked.
    .alert(asking?.title ?? "", isPresented: askingShown, presenting: asking) { ask in
      Button(ask.verb, role: ask.action == .delete ? .destructive : nil) { perform(ask) }
        .disabled(!canPerform(ask))
      Button("Cancel", role: .cancel) {}
    } message: { ask in
      if ask.action == .delete { Text("This can't be undone.") }
    }
    .messagesScrollEdges()
    .messagesAmbientGround()
    .messagesBar(edge: .bottom) {
      ConnectionStatusBanner(store: gateways.current)
        .padding(.bottom, MessagesStyle.bottomInset)
    }
    // The title sits in the bar beside the back button, not as a large title under it, so
    // the list starts higher.
    .navigationTitle("Agents")
    .nessaInlineNavigationTitle()
    .toolbar { BarTitle("Agents") }
  }

  /// Each asks first; nothing goes on one swipe.
  @ViewBuilder private func removals(_ id: GatewayItemID) -> some View {
    Button {
      ask(id, .delete)
    } label: {
      Label("Delete", systemImage: "trash")
    }
    .tint(MessagesStyle.danger)
    .disabled(!gateways.canDelete(id))
    // Archived chats come back from Settings, under Archived chats.
    Button("Archive", systemImage: "archivebox") { ask(id, .archive) }
      .tint(MessagesStyle.archiveAction)
      .disabled(!gateways.canArchive(id))
  }

  private func canPerform(_ ask: ChatRemoval) -> Bool {
    switch ask.action {
    case .delete: return gateways.canDelete(ask.id)
    case .archive: return gateways.canArchive(ask.id)
    }
  }

  /// The open question can still be done on the Mac that holds its chat.
  private var askingPossible: Bool {
    asking.map(canPerform) ?? true
  }

  private var askingShown: Binding<Bool> {
    Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })
  }

  private func ask(_ id: GatewayItemID, _ action: ChatRemoval.Action) {
    // Asked on the next turn of the run loop, after the swipe that asked has begun closing:
    // presented in the same update, the alert could be dropped.
    Task { asking = ChatRemoval(id: id, action: action) }
  }

  private func perform(_ ask: ChatRemoval) {
    guard canPerform(ask) else { return }
    let id = ask.id
    // Fades the row out where it stands, then takes it away. Timed rather than waiting on the
    // fade's completion, which can fire at once when the list redraws the row.
    withAnimation(reduceMotion ? nil : NessaMotion.standard(MessagesStyle.rowFadeOut)) {
      _ = fading.insert(id)
    }
    Task {
      if !reduceMotion { try? await Task.sleep(for: .seconds(MessagesStyle.rowFadeOut)) }
      withAnimation(reduceMotion ? nil : NessaMotion.enter) { _ = leaving.insert(id) }
      switch ask.action {
      case .delete:
        // The store hides a chat the moment its deletion starts.
        await gateways.deleteConversation(id)
      case .archive:
        // The store moves the chat only once the list has closed up, outside any animation,
        // so its update can't jolt the list mid-close.
        try? await Task.sleep(for: .seconds(MessagesStyle.rowSettle))
        await gateways.setArchived(true, conversationID: id)
      }
      // A chat the gateway kept comes back on the same spring.
      withAnimation(reduceMotion ? nil : NessaMotion.enter) {
        leaving.remove(id)
        fading.remove(id)
      }
    }
  }

  private func waiting(
    _ id: GatewayItemID, permission: NessaPermission, owner: MessagesViewModel, macLabel: String?
  ) -> some View {
    Button { onRead(id) } label: {
      WaitingCard(
        permission: permission, source: owner.decisionSource(for: id.raw),
        agent: owner.knownAgent(for: id.raw), computerLabel: macLabel, chosen: id == shown)
    }
    .buttonStyle(NessaPressStyle(scale: MessagesStyle.headerPressScale))
    .padding(.horizontal, TasksStyle.gutter)
    .padding(.bottom, TasksStyle.cardSpacing)
  }

  private func approval(
    _ id: GatewayItemID, permission: NessaPermission, owner: MessagesViewModel, macLabel: String?
  ) -> some View {
    let channelName = owner.projectName(of: id.raw)
    return ReviewCard(
      permission: permission,
      source: AskSource(
        chatName: owner.chatName(id.raw), channelName: channelName, macName: macLabel,
        onOpen: { onOpen(id) }),
      onRead: { onRead(id) }
    ) { option in await gateways.answer(permission, option: option, in: id) }
    .padding(.horizontal, MessagesStyle.agentsCardGutter)
    .padding(.bottom, NessaSpacing.sm)
  }

  private func chips(_ counts: [AgentsGroup: Int], showing: AgentsGroup?) -> some View {
    ScrollView(.horizontal) {
      HStack(spacing: NessaSpacing.xs) {
        chip("All", selected: showing == nil) { self.group = nil }
        ForEach(AgentsGroup.allCases, id: \.self) { group in
          let count = counts[group, default: 0]
          if count > 0 {
            chip("\(group.title) \(count)", selected: showing == group) {
              self.group = showing == group ? nil : group
            }
          }
        }
      }
      .padding(.horizontal, MessagesStyle.horizontal)
    }
    .scrollIndicators(.hidden)
    // The list's bottom margin is for its own end, not this row's.
    .contentMargins(.bottom, 0, for: .scrollContent)
    .padding(.top, NessaSpacing.sm)
  }

  private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
    Button {
      withAnimation(reduceMotion ? nil : NessaMotion.standard()) { action() }
    } label: {
      Text(title).font(MessagesStyle.preview.weight(selected ? .semibold : .regular))
        .padding(.horizontal, MessagesStyle.chipInset)
        .frame(minHeight: MessagesStyle.chipHeight)
        .foregroundStyle(selected ? MessagesStyle.background : MessagesStyle.foreground)
        .background(
          selected ? AnyShapeStyle(MessagesStyle.foreground) : AnyShapeStyle(NessaColor.card),
          in: Capsule())
        .overlay(Capsule().stroke(NessaColor.hairline, lineWidth: selected ? 0 : 1))
    }
    .buttonStyle(.nessaPress)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private func row(
    _ id: GatewayItemID, group: AgentsGroup, owner: MessagesViewModel, macLabel: String?
  ) -> some View {
    let conversation = owner.conversations.first { $0.id == id.raw }
    return Button { onOpen(id) } label: {
      HStack(spacing: MessagesStyle.agentsRowGap) {
        NessaIcon(.chats, size: MessagesStyle.rowIcon)
          .foregroundStyle(group == .earlier ? MessagesStyle.secondary : MessagesStyle.foreground)
        VStack(alignment: .leading, spacing: MessagesStyle.rowLineGap) {
          Text(owner.chatName(id.raw)).font(MessagesStyle.sidebarRow)
            .fontWeight(group == .finished ? .semibold : .regular)
            .lineLimit(1)
          Text(detail(conversation, group: group, owner: owner)).font(MessagesStyle.preview)
            .foregroundStyle(MessagesStyle.secondary).lineLimit(1)
            .nessaShimmer(active: group == .working)
        }
        Spacer(minLength: 0)
        if let macLabel {
          MacSourceLabel(name: macLabel)
        }
      }
      .foregroundStyle(MessagesStyle.foreground)
      .padding(.horizontal, MessagesStyle.horizontal - NessaSpacing.xs)
      .padding(.vertical, MessagesStyle.agentsRowInset)
      .background(
        id == shown ? WorkStyle.chosenFill : .clear,
        in: RoundedRectangle(cornerRadius: WorkStyle.rowRadius, style: .continuous)
      )
      .padding(.horizontal, NessaSpacing.xs)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel(
      macLabel.map { "\(owner.chatName(id.raw)), \($0), \(group.title)" }
        ?? "\(owner.chatName(id.raw)), \(group.title)")
  }

  private func detail(
    _ conversation: NessaConversation?, group: AgentsGroup, owner: MessagesViewModel
  ) -> String {
    switch group {
    case .needsYou: return "Waiting for your answer"
    case .working: return "\(owner.agentName(for: conversation?.id ?? "")) is working…"
    case .finished, .earlier: return conversation?.preview ?? "New conversation"
    }
  }
}

/// A chat waiting on the alert, and what will happen to it.
private struct ChatRemoval {
  enum Action { case delete, archive }
  let id: GatewayItemID
  let action: Action
  var verb: String { action == .delete ? "Delete" : "Archive" }
  var title: String { "\(verb) this chat?" }
}
