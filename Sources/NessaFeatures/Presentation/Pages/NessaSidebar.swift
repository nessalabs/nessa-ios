import NessaDesignSystem
import SwiftUI

/// The sidebar under the home screen: Decisions, Agents, Tasks, Pinned projects (when any are
/// pinned), and Recents for quick thread access, with Settings and New chat at its foot.
struct NessaSidebar: View {
  var gateways: GatewaysViewModel
  var desktop: LinkedDesktop?
  var organization: HostedOrganization?
  let onDecisions: () -> Void
  let onAgents: () -> Void
  /// Every project's tasks, and how many are in progress; nil where the Mac keeps no tasks.
  var tasks: (active: Int, action: () -> Void)? = nil
  let onChannel: (GatewayItem<NessaChannel>) -> Void
  let onOpenChat: (GatewayItemID) -> Void
  /// Whether New chat can start one: on the clear computer, or on any while none is clear.
  let canStartNewChat: Bool
  let onNewChat: () -> Void
  let onSettings: () -> Void
  /// Every project, where there is no Projects tab to list them; the pinned ones otherwise.
  var listsProjects = false
  /// Puts the sidebar away where it stands beside the columns; nil where it slides over them.
  var onHide: (() -> Void)? = nil

  private var store: MessagesViewModel { gateways.current }

  private var summary: ConnectionStatusSummary {
    ConnectionStatusSummary.resolve(store: store, desktop: desktop, organization: organization)
  }

  private var showConnectionBadge: Bool {
    guard let addr = store.currentGatewayAddress else { return true }
    return !addr.hasPrefix("mock://")
  }

  private var recentChats: [GatewayItem<NessaConversation>] {
    Array(gateways.recents.prefix(7))
  }

  var body: some View {
    let pinnedProjectGroups = gateways.projects.compactMap {
      group -> ProjectGroup<GatewayItem<NessaChannel>>? in
      let pinned = group.channels.filter { item in
        gateways.store(for: item.gateway)?.isProjectPinned(item.value.channelId) == true
      }
      guard !pinned.isEmpty else { return nil }
      return ProjectGroup(computer: group.computer, headed: group.headed, channels: pinned)
    }
    let activity = gateways.projectActivity(
      on: listsProjects ? gateways.projects : pinnedProjectGroups)
    let showMacLabel = gateways.showsComputerLabels
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        row(
          "Decisions",
          icon: .decisions,
          trailing: decisionsHint,
          highlight: gateways.agentsGlance.count(.needsYou) > 0,
          action: onDecisions)
        row("Agents", icon: .agents, trailing: agentsHint, action: onAgents)
        if let tasks {
          row(
            "Tasks", icon: .tasks, trailing: tasks.active > 0 ? "\(tasks.active) active" : nil,
            action: tasks.action)
        }

        if listsProjects {
          section("Projects")
          ForEach(gateways.projects.flatMap(\.channels)) { item in
            projectRow(item, activity: activity[item.id] ?? ProjectActivity())
          }
        } else if !pinnedProjectGroups.isEmpty {
          section("Pinned")
          ForEach(Array(pinnedProjectGroups.enumerated()), id: \.offset) { _, group in
            if group.headed, let computer = group.computer {
              MacGroupHeader(computer: computer)
            }
            ForEach(group.channels) { item in
              projectRow(item, activity: activity[item.id] ?? ProjectActivity())
            }
          }
        }

        if !recentChats.isEmpty {
          section("Recents")
          ForEach(recentChats) { item in
            recentRow(item, macLabel: showMacLabel ? gateways.label(for: item.gateway) : nil)
          }
        }
      }
      .padding(.horizontal, NessaSpacing.xs)
      .padding(.bottom, NessaSpacing.md)
    }
    .scrollIndicators(.hidden)
    .messagesScrollEdges()
    // Rows scrolled up fade out under the title instead of running into it.
    .mask {
      VStack(spacing: 0) {
        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
          .frame(height: NessaSpacing.md)
        Color.black
      }
    }
    // The title stays put above the list, outside the fade and the scroll edge's blur, which
    // only ever touch rows passing under it.
    .safeAreaInset(edge: .top, spacing: 0) { title }
    .safeAreaInset(edge: .bottom, spacing: 0) { foot }
    .background(MessagesStyle.background.ignoresSafeArea())
  }

  private var title: some View {
    HStack(alignment: .firstTextBaseline, spacing: NessaSpacing.sm) {
      if gateways.showsComputerSwitcher {
        ComputerFilterMenu(gateways: gateways)
        Spacer(minLength: NessaSpacing.xs)
      } else {
        Text("Nessa").font(MessagesStyle.sidebarTitle).foregroundStyle(MessagesStyle.foreground)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: NessaSpacing.xs)
        if showConnectionBadge {
          Button(action: onSettings) {
            NessaStatusBadge(state: summary.state, label: summary.label)
          }
          .buttonStyle(.nessaPress)
          .accessibilityLabel("Connection status: \(summary.label)")
        }
      }
    }
    .overlay(alignment: .trailing) {
      if let onHide {
        Button(action: onHide) {
          NessaIcon(.sidebar).foregroundStyle(MessagesStyle.secondary)
            .frame(width: WorkStyle.tabHeight, height: WorkStyle.tabHeight)
        }
        .buttonStyle(.nessaPress)
        .accessibilityLabel("Hide sidebar")
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .frame(height: onHide == nil ? nil : WorkScreenStyle.titleHeight)
    .padding(.horizontal, NessaSpacing.md + NessaSpacing.xs)
    .padding(.top, onHide == nil ? MessagesStyle.sidebarTitleTop : WorkScreenStyle.titleTop)
    .padding(.bottom, onHide == nil ? NessaSpacing.sm : 0)
    .background(MessagesStyle.background)
  }

  private func projectRow(_ item: GatewayItem<NessaChannel>, activity: ProjectActivity) -> some View
  {
    let channel = item.value
    let owner = gateways.store(for: item.gateway)
    let unread = activity.unread
    let waiting = activity.waiting
    return Button { onChannel(item) } label: {
      HStack(spacing: NessaSpacing.sm) {
        NessaIcon(.folder)
          .frame(width: MessagesStyle.sidebarIcon)
          .foregroundStyle(MessagesStyle.secondary)
        NessaNameAndEnd {
          Text(channel.name)
            .font(MessagesStyle.sidebarRow)
            .unreadEmphasis(unread: unread)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
          StatusAccessory(waiting: waiting)
        }
      }
      .foregroundStyle(MessagesStyle.foreground)
      .padding(.horizontal, NessaSpacing.sm).padding(.vertical, NessaSpacing.xxs)
      .frame(minHeight: MessagesStyle.sidebarRowHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .contextMenu {
      if let owner {
        Button {
          owner.toggleProjectPin(channel.channelId)
        } label: {
          Label("Unpin project", systemImage: "pin.slash")
        }
      }
    }
    .accessibilityLabel(Self.label(channel.name, waiting: waiting, unread: unread))
  }

  private func recentRow(_ item: GatewayItem<NessaConversation>, macLabel: String?) -> some View {
    let conversation = item.value
    let owner = gateways.store(for: item.gateway)
    let waiting = owner?.waitingPermission(in: conversation.id) != nil
    let unread = owner?.unreadChats.contains(conversation.id) == true
    let name = owner?.chatName(conversation.id) ?? conversation.title ?? "New conversation"
    return Button { onOpenChat(item.id) } label: {
      NessaNameAndEnd {
        Text(name)
          .font(MessagesStyle.sidebarRow)
          .unreadEmphasis(unread: unread)
          .lineLimit(1)
          .truncationMode(.tail)
          // The name takes all the free width, and gives way before the Mac label (priority -1)
          // and "Waiting" do.
          .frame(maxWidth: .infinity, alignment: .leading)
          .layoutPriority(-2)
        if let macLabel {
          MacSourceLabel(name: macLabel)
        }
        StatusAccessory(waiting: waiting)
      }
      .padding(.horizontal, NessaSpacing.sm).padding(.vertical, NessaSpacing.xxs)
      .frame(minHeight: MessagesStyle.sidebarRowHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel(
      Self.label(name, macLabel: macLabel, waiting: waiting, unread: unread))
  }

  private static func label(
    _ name: String, macLabel: String? = nil, waiting: Bool, unread: Bool
  ) -> String {
    var parts = [name]
    if let macLabel { parts.append(macLabel) }
    if waiting { parts.append("waiting on you") } else if unread { parts.append("unread") }
    return parts.joined(separator: ", ")
  }

  private var foot: some View {
    HStack {
      Button(action: onSettings) {
        NessaProfileDisc(size: MessagesStyle.homeButton)
      }
      .buttonStyle(.nessaPress)
      .accessibilityLabel("Settings")
      Spacer()
      Button(action: onNewChat) {
        // Large text in a narrow sidebar leaves room for the plus alone.
        ViewThatFits(in: .horizontal) {
          HStack(spacing: NessaSpacing.xs) {
            newChatIcon
            Text("New chat").lineLimit(1).fixedSize()
          }
          .padding(.horizontal, NessaSpacing.md)
          newChatIcon.frame(minWidth: MessagesStyle.homeButton)
        }
        .font(MessagesStyle.sidebarRow.weight(.medium))
        .frame(minHeight: MessagesStyle.homeButton)
        .foregroundStyle(MessagesStyle.background)
        .background(MessagesStyle.foreground, in: Capsule())
      }
      .buttonStyle(.nessaPress)
      .accessibilityLabel("New chat")
      .disabled(!canStartNewChat)
    }
    .padding(.horizontal, NessaSpacing.md)
    .padding(.bottom, NessaSpacing.xs)
    // The list fades out under the foot instead of running behind its buttons.
    .background {
      LinearGradient(
        stops: [
          .init(color: MessagesStyle.background, location: 0),
          .init(color: MessagesStyle.background, location: 0.6),
          .init(color: MessagesStyle.background.opacity(0), location: 1),
        ], startPoint: .bottom, endPoint: .top
      )
      .padding(.top, -MessagesStyle.footerRise)
      .ignoresSafeArea(edges: .bottom)
    }
  }

  private var newChatIcon: some View {
    NessaIcon(.plus, size: MessagesStyle.newChatIcon, weight: MessagesStyle.newChatIconWeight)
  }

  private func section(_ title: String) -> some View {
    Text(title).font(MessagesStyle.sidebarSection).foregroundStyle(MessagesStyle.secondary)
      .padding(.horizontal, NessaSpacing.sm)
      .padding(.top, NessaSpacing.lg).padding(.bottom, NessaSpacing.xxs)
      .accessibilityAddTraits(.isHeader)
  }

  /// How many decisions are waiting on the person right now across all live Macs.
  private var decisionsHint: String? {
    let waiting = gateways.agentsGlance.count(.needsYou)
    return waiting > 0 ? "\(waiting)" : nil
  }

  /// What the Agents row says beside its name: how many work right now across all live Macs.
  private var agentsHint: String? {
    let working = gateways.agentsGlance.count(.working)
    return working > 0 ? "\(working) working" : nil
  }

  private func row(
    _ title: String, icon: NessaIconName, trailing: String? = nil, highlight: Bool = false,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: NessaSpacing.sm) {
        NessaIcon(icon).frame(width: MessagesStyle.sidebarIcon)
        // A sidebar too narrow for "3 working" says "3".
        ViewThatFits(in: .horizontal) {
          rowWords(title, trailing, highlight: highlight)
          rowWords(title, trailing.flatMap { $0.split(separator: " ").first.map(String.init) },
            highlight: highlight)
        }
      }
      .font(MessagesStyle.sidebarRow).foregroundStyle(MessagesStyle.foreground)
      .padding(.horizontal, NessaSpacing.sm)
      .frame(minHeight: MessagesStyle.sidebarRowHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel([title, trailing].compactMap(\.self).joined(separator: ", "))
  }

  private func rowWords(_ title: String, _ trailing: String?, highlight: Bool) -> some View {
    HStack(spacing: NessaSpacing.sm) {
      Text(title)
      Spacer(minLength: 0)
      if let trailing {
        Text(trailing)
          .font(MessagesStyle.preview)
          .unreadEmphasis(unread: highlight)
          .fixedSize()
      }
    }
    .lineLimit(1)
  }
}
