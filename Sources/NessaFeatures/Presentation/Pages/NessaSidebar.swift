import NessaDesignSystem
import SwiftUI

/// The sidebar under the home screen: Decisions, Agents, Projects (with folder
/// icons), and Recents for quick thread access, with Settings and New chat at
/// its foot.
struct NessaSidebar: View {
  var store: MessagesViewModel
  var desktop: LinkedDesktop?
  var organization: HostedOrganization?
  let onDecisions: () -> Void
  let onAgents: () -> Void
  /// Every project's tasks, and how many are in progress; nil where the Mac keeps no tasks.
  var tasks: (active: Int, action: () -> Void)? = nil
  let onChannel: (NessaChannel) -> Void
  let onOpenChat: (String) -> Void
  let onNewChat: () -> Void
  let onSettings: () -> Void

  private var summary: ConnectionStatusSummary {
    ConnectionStatusSummary.resolve(store: store, desktop: desktop, organization: organization)
  }

  private var showConnectionBadge: Bool {
    guard let addr = store.currentGatewayAddress else { return true }
    return !addr.hasPrefix("mock://")
  }

  private var recentChats: [NessaConversation] {
    Array(store.visibleConversations.prefix(7))
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        row(
          "Decisions",
          icon: .decisions,
          trailing: decisionsHint,
          highlight: store.agentsGlance.count(.needsYou) > 0,
          action: onDecisions)
        row("Agents", icon: .agents, trailing: agentsHint, action: onAgents)
        if let tasks {
          row(
            "Tasks", icon: .tasks, trailing: tasks.active > 0 ? "\(tasks.active) active" : nil,
            action: tasks.action)
        }

        if !store.channels.isEmpty {
          section("Projects")
          ForEach(store.channels) { channel in
            projectRow(channel)
          }
        }

        if !recentChats.isEmpty {
          section("Recents")
          ForEach(recentChats) { conversation in
            recentRow(conversation)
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
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, NessaSpacing.md + NessaSpacing.xs)
    .padding(.top, MessagesStyle.sidebarTitleTop).padding(.bottom, NessaSpacing.sm)
    .background(MessagesStyle.background)
  }

  private func projectRow(_ channel: NessaChannel) -> some View {
    let unread = hasUnread(channel)
    let waiting = hasWaiting(channel)
    return Button { onChannel(channel) } label: {
      HStack(spacing: NessaSpacing.sm) {
        NessaIcon(.folder)
          .frame(width: MessagesStyle.sidebarIcon)
          .foregroundStyle(MessagesStyle.secondary)
        Text(channel.name)
          .font(MessagesStyle.sidebarRow)
          .lineLimit(1)
          .truncationMode(.tail)
        Spacer(minLength: 0)
        stateDot(waiting: waiting, unread: unread)
      }
      .foregroundStyle(MessagesStyle.foreground)
      .padding(.horizontal, NessaSpacing.sm)
      .frame(height: MessagesStyle.sidebarRowHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel(Self.label(channel.name, waiting: waiting, unread: unread))
  }

  private func recentRow(_ conversation: NessaConversation) -> some View {
    let waiting = store.waitingPermission(in: conversation.id) != nil
    let unread = store.unreadChats.contains(conversation.id)
    let name = store.chatName(conversation.id)
    return Button { onOpenChat(conversation.id) } label: {
      HStack(spacing: NessaSpacing.xs) {
        Text(name)
          .font(MessagesStyle.sidebarRow)
          .foregroundStyle(unread || waiting ? MessagesStyle.foreground : MessagesStyle.secondary)
          .lineLimit(1)
          .truncationMode(.tail)
        Spacer(minLength: 0)
        stateDot(waiting: waiting, unread: unread)
      }
      .padding(.horizontal, NessaSpacing.sm)
      .frame(height: MessagesStyle.sidebarRowHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel(Self.label(name, waiting: waiting, unread: unread))
  }

  /// Amber when a chat waits on the person, the accent when it is only unread.
  @ViewBuilder private func stateDot(waiting: Bool, unread: Bool) -> some View {
    if waiting || unread {
      Circle()
        .fill(waiting ? NessaColor.warning : NessaColor.accent)
        .frame(width: MessagesStyle.statusDot, height: MessagesStyle.statusDot)
        .accessibilityHidden(true)
    }
  }

  private static func label(_ name: String, waiting: Bool, unread: Bool) -> String {
    waiting ? "\(name), waiting on you" : unread ? "\(name), unread" : name
  }

  private func hasUnread(_ channel: NessaChannel) -> Bool {
    store.conversations(inChannel: channel.id).contains { store.unreadChats.contains($0.id) }
  }

  private func hasWaiting(_ channel: NessaChannel) -> Bool {
    store.conversations(inChannel: channel.id).contains {
      store.waitingPermission(in: $0.id) != nil
    }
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
        HStack(spacing: NessaSpacing.xs) {
          NessaIcon(.plus, size: MessagesStyle.newChatIcon, weight: MessagesStyle.newChatIconWeight)
          Text("New chat")
        }
          .font(MessagesStyle.sidebarRow.weight(.medium))
          .padding(.horizontal, NessaSpacing.lg)
          .frame(height: MessagesStyle.homeButton)
          .foregroundStyle(MessagesStyle.background)
          .background(MessagesStyle.foreground, in: Capsule())
      }
      .buttonStyle(.nessaPress)
      .disabled(!store.canCreateChat)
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

  private func section(_ title: String) -> some View {
    Text(title).font(MessagesStyle.sidebarSection).foregroundStyle(MessagesStyle.secondary)
      .padding(.horizontal, NessaSpacing.sm)
      .padding(.top, NessaSpacing.lg).padding(.bottom, NessaSpacing.xxs)
      .accessibilityAddTraits(.isHeader)
  }

  /// How many decisions are waiting on the person right now.
  private var decisionsHint: String? {
    let waiting = store.agentsGlance.count(.needsYou)
    return waiting > 0 ? "\(waiting)" : nil
  }

  /// What the Agents row says beside its name: how many work right now, if any.
  private var agentsHint: String? {
    let working = store.agentsGlance.count(.working)
    return working > 0 ? "\(working) working" : nil
  }

  private func row(
    _ title: String, icon: NessaIconName, trailing: String? = nil, highlight: Bool = false,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: NessaSpacing.sm) {
        NessaIcon(icon).frame(width: MessagesStyle.sidebarIcon)
        Text(title).lineLimit(1)
        Spacer(minLength: 0)
        if let trailing {
          HStack(spacing: NessaSpacing.xs) {
            if highlight {
              Circle()
                .fill(NessaColor.accent)
                .frame(width: MessagesStyle.statusDot, height: MessagesStyle.statusDot)
            }
            Text(trailing)
              .font(MessagesStyle.preview.weight(highlight ? .semibold : .regular))
              .foregroundStyle(highlight ? MessagesStyle.foreground : MessagesStyle.secondary)
          }
        }
      }
      .font(MessagesStyle.sidebarRow).foregroundStyle(MessagesStyle.foreground)
      .padding(.horizontal, NessaSpacing.sm)
      .frame(height: MessagesStyle.sidebarRowHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
  }
}
