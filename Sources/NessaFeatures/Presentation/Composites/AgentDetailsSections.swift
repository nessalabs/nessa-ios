import NessaDesignSystem
import SwiftUI

/// A Nessa card with a small labelled heading: an icon in the accent ink and a quiet caps title.
struct AgentDetailsSection<Content: View>: View {
  let title: String
  var symbol = "circle.grid.2x2"
  @ViewBuilder let content: () -> Content
  var body: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      AgentDetailsLine(symbol: symbol) {
        Text(title.uppercased()).tracking(AgentDetailsStyle.sectionLabelTracking)
      }
      .font(AgentDetailsStyle.sectionLabel).foregroundStyle(MessagesStyle.secondary)
      .accessibilityAddTraits(.isHeader)
      content().font(MessagesStyle.body).foregroundStyle(MessagesStyle.foreground)
    }.frame(maxWidth: .infinity, alignment: .leading)
      .padding(NessaSpacing.md)
      .nessaCard()
  }
}

/// An icon and its text, the icon in a fixed-width slot. A card's heading and its rows use the
/// same slot, so their text starts on one line however wide each glyph is.
struct AgentDetailsLine<Title: View>: View {
  let symbol: String
  @ViewBuilder let title: () -> Title
  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: NessaSpacing.xs) {
      Image(systemName: symbol).font(AgentDetailsStyle.sectionLabel)
        .foregroundStyle(MessagesStyle.secondary)
        .frame(width: AgentDetailsStyle.sectionIconWidth)
      title()
    }
  }
}

extension AgentDetailsSection where Content == Text {
  init(title: String, symbol: String = "info.circle", text: String) {
    self.title = title
    self.symbol = symbol
    self.content = { Text(text) }
  }
}

struct AgentOverview: View {
  let profile: AgentProfile?
  /// The model this chat runs, as the gateway reports it.
  let model: String?
  var body: some View {
    AgentModelSection(profile: profile, model: model)
    if let prompt = profile?.prompt, !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      AgentDetailsSection(title: "Agent prompt", symbol: "text.quote") {
        Text(prompt).textSelection(.enabled).lineSpacing(NessaSpacing.xxs)
      }
    }
    AgentDetailsSection(title: "Access granted", symbol: "checkmark.shield") {
      if let access = profile?.grantedAccess {
        if access.isEmpty {
          Text("No granted access reported.").foregroundStyle(MessagesStyle.secondary)
        } else {
          VStack(alignment: .leading, spacing: NessaSpacing.xs) {
            ForEach(Array(access.enumerated()), id: \.offset) { _, item in
              AgentDetailsLine(symbol: "checkmark") { Text(item) }
            }
          }
        }
      } else {
        Text(
          "The connected service hasn’t supplied a granted-access list."
        )
      }
    }
  }
}

struct AgentArtifacts: View {
  let conversation: NessaConversationView?
  var store: MessagesViewModel
  var body: some View {
    let artifacts = ConversationArtifact.collect(from: conversation?.messages ?? [])
    if conversation == nil {
      AgentDetailsSection(
        title: "Artifacts unavailable", symbol: "hourglass",
        text: "Conversation history hasn’t loaded yet.")
    } else if artifacts.isEmpty {
      AgentDetailsSection(
        title: "No artifacts yet", symbol: "square.stack",
        text: "Images and files will appear here.")
    } else {
      LazyVStack(alignment: .leading, spacing: NessaSpacing.md) {
        ForEach(artifacts) { artifact in
          switch artifact.content {
          case .image(let image):
            PhotoAttachment(id: artifact.id) { await store.imageData(for: image) }
          case .file(let file):
            AgentFileArtifact(file: file)
          }
        }
      }
    }
  }
}

/// The chat's model and the others its agent offers, all as `agents.list` reports them; the
/// phone keeps no model catalogue of its own.
struct AgentModelSection: View {
  let profile: AgentProfile?
  let model: String?

  private var currentID: String? { model ?? profile?.defaultModel }

  var body: some View {
    let models = profile?.models ?? []
    AgentDetailsSection(title: "Model", symbol: "cpu") {
      if models.isEmpty {
        Text(currentID ?? "Not reported by the connected service.")
          .foregroundStyle(currentID == nil ? MessagesStyle.secondary : MessagesStyle.foreground)
      } else {
        VStack(alignment: .leading, spacing: NessaSpacing.xs) {
          ForEach(models) { option in
            AgentDetailsLine(symbol: option.id == currentID ? "checkmark" : "circle") {
              HStack(spacing: NessaSpacing.xs) {
                Text(option.displayName)
                  .foregroundStyle(
                    option.id == currentID ? MessagesStyle.foreground : MessagesStyle.secondary)
                if option.supportsImages {
                  Image(systemName: "photo")
                    .font(MessagesStyle.smallIcon)
                    .foregroundStyle(MessagesStyle.secondary)
                    .accessibilityLabel("Reads photos")
                }
              }
            }
            .accessibilityAddTraits(option.id == currentID ? .isSelected : [])
          }
        }
      }
    }
  }
}
