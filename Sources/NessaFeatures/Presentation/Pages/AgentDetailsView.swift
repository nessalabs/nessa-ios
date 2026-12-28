import NessaDesignSystem
import SwiftUI

struct AgentDetailsView: View {
  let name: String
  let conversationID: String
  var store: MessagesViewModel
  /// The chat's computer and its ports; without them the chat can't be handed off
  /// or run differently.
  var work: WorkContext? = nil
  @State private var handingOff = false
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var conversation: NessaConversationView? { store.shownView(conversationID) }
  private var profile: AgentProfile? {
    let id = conversation?.runtime?.agent ?? store.agentID(for: conversationID)
    return store.agentProfiles.first { $0.id == id }
  }

  /// Only a project's chat can go to someone else.
  private var canHandOff: Bool {
    work?.work.handoffs != nil
      && store.conversations.first { $0.id == conversationID }?.channelId != nil
  }

  private var working: Bool {
    conversation?.messages.contains { $0.status == "running" } == true
  }

  var body: some View {
    ScrollView {
      // Just the overview: the chat's artifacts live on its project's Artifacts page.
      LazyVStack(alignment: .leading, spacing: NessaSpacing.lg) {
        let summary = AgentDetailsSummary(profile: profile, working: working)
        if summary.hasContent { summary }
        content
      }
      .padding(.horizontal, MessagesStyle.horizontal)
      .padding(.top, NessaSpacing.xs)
      .padding(.bottom, NessaSpacing.xl)
      .animation(reduceMotion ? nil : NessaMotion.morph, value: working)
    }
    .messagesScrollEdges()
    .messagesBar(edge: .top) { header.messagesHeaderGrain() }
    .foregroundStyle(MessagesStyle.foreground)
    .messagesAmbientGround()
    .presentationDragIndicator(.visible)
    .presentationBackground(MessagesStyle.background)
    .presentationCornerRadius(AgentDetailsStyle.cardRadius * 2)
  }

  private var header: some View {
    HStack(spacing: NessaSpacing.sm) {
      // The agent and the close button share one row and one centre line.
      AgentDetailsIdentity(name: name, seed: conversationID, working: working)
      Spacer(minLength: NessaSpacing.xs)
      Button { dismiss() } label: {
        Image(systemName: "xmark").font(MessagesStyle.icon)
          .frame(width: MessagesStyle.controlHeight, height: MessagesStyle.controlHeight)
          .messagesGlass()
      }
      .buttonStyle(.nessaPress)
      .accessibilityLabel("Close details")
    }
    .frame(minHeight: MessagesStyle.controlHeight)
    .padding(.horizontal, MessagesStyle.horizontal)
    .padding(.top, NessaSpacing.sm)
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.lg) {
      if let conversation, conversation.hasUndisplayedContent {
        Text("Showing the conversation history supplied by Nessa. Earlier items may be missing.")
          .font(MessagesStyle.caption).foregroundStyle(MessagesStyle.secondary)
      }
      if let error = conversation?.interactionViewError {
        AgentDetailsSection(title: "Conversation unavailable", text: error)
      }
      if let starting = work?.work.starting, let profile, let run = conversation?.run {
        WorkRunChoices(chat: conversationID, run: run, agent: profile, starting: starting)
      } else {
        AgentModelSection(profile: profile, model: conversation?.runtime?.model)
      }
      AgentOverview(profile: profile)
      if let work, canHandOff {
        Button { handingOff = true } label: {
          HStack(spacing: NessaSpacing.sm) {
            NessaIcon(.handoff, size: MessagesStyle.rowIcon)
            Text("Hand off").font(MessagesStyle.body)
            Spacer(minLength: 0)
          }
          .frame(minHeight: MessagesStyle.controlHeight)
          .contentShape(Rectangle())
        }
        .buttonStyle(.nessaPress)
        .sheet(isPresented: $handingOff) {
          HandOffSheet(context: work, chat: conversationID)
        }
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
