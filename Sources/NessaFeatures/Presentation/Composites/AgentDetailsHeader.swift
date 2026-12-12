import NessaDesignSystem
import SwiftUI

/// The agent's disc and name, in the sheet's header row beside the close button.
struct AgentDetailsIdentity: View {
  let name: String
  let seed: String
  let working: Bool
  var body: some View {
    HStack(spacing: NessaSpacing.sm) {
      AgentAvatar(seed: seed, size: AgentDetailsStyle.heroAvatar, working: working)
      Text(name).font(AgentDetailsStyle.title).lineLimit(1).truncationMode(.tail)
    }.accessibilityElement(children: .combine)
  }
}

/// Under the header row: what the agent is for and the model it answers with.
struct AgentDetailsSummary: View {
  let profile: AgentProfile?
  let working: Bool
  /// False when there is nothing to show, so the sheet leaves no empty gap for it.
  var hasContent: Bool {
    profile?.description?.isEmpty == false || working
  }
  var body: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      if let description = profile?.description, !description.isEmpty {
        Text(description).font(AgentDetailsStyle.subtitle)
          .foregroundStyle(MessagesStyle.secondary).lineLimit(2)
      }
      if working {
        NessaChip("Working", tint: MessagesStyle.foreground)
          .transition(.scale.combined(with: .opacity))
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

struct AgentDetailsTabs: View {
  @Binding var selection: AgentDetailsTab
  var body: some View {
    SegmentedTabs(
      tabs: AgentDetailsTab.allCases, title: \.rawValue, selection: $selection,
      accessibilityLabel: "Agent details")
  }
}
