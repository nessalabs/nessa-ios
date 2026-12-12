import NessaDesignSystem
import SwiftUI

/// Every artifact a project's chats hold, newest first under "This week" and "Earlier". The
/// gateway has no project-wide artifacts query, so the page reads the project's chats itself:
/// only once it is shown, a few at a time, through the computer's own store, which keeps what
/// it read so coming back reads nothing again.
struct ProjectArtifactsView: View {
  /// The computer's store the project lives on.
  var store: MessagesViewModel
  let channel: NessaChannel
  /// Shown rather than kept alive behind another pill: only a shown page reads chats.
  let active: Bool
  /// Opens a chat by its raw id, for a file, which the phone can't open by itself.
  let onOpenChat: (String) -> Void
  @State private var reading = false
  @State private var photo: Data?

  /// Chats read at once, and the most recent chats read at all.
  static let readWidth = 4
  static let readLimit = 50

  private var chats: [NessaConversation] {
    Array(store.conversations(inChannel: channel.id).prefix(Self.readLimit))
  }

  var body: some View {
    let chats = chats
    let artifacts = ProjectArtifacts.collect(
      chats.map { chat in
        let view: NessaConversationView? =
          if case .available(let view) = store.previewState(for: chat.id) { view } else { nil }
        return .init(conversation: chat, title: store.chatName(chat.id), view: view)
      })
    let sections = ProjectArtifacts.sections(artifacts)

    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        if sections.isEmpty {
          Group {
            if reading {
              ProgressView().tint(MessagesStyle.secondary)
            } else {
              Text("No artifacts yet")
                .font(MessagesStyle.body)
                .foregroundStyle(MessagesStyle.secondary)
            }
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, NessaSpacing.xl)
        } else {
          ForEach(sections) { section in
            Text(section.period.rawValue)
              .font(MessagesStyle.sidebarSection)
              .foregroundStyle(MessagesStyle.secondary)
              .padding(.top, ArtifactsStyle.sectionGap)
              .padding(.bottom, NessaSpacing.xxs)
              .accessibilityAddTraits(.isHeader)
            ForEach(section.artifacts) { artifact in
              Button { open(artifact) } label: { ProjectArtifactRow(artifact: artifact) }
                .buttonStyle(.nessaPress)
            }
          }
        }
      }
      .padding(.horizontal, MessagesStyle.horizontal)
      .padding(.bottom, NessaSpacing.xl)
    }
    .messagesScrollEdges()
    .messagesAmbientGround()
    .task(id: active) {
      guard active else { return }
      reading = true
      let store = store
      await BoundedConcurrency.forEach(chats.map(\.id), limit: Self.readWidth) { id in
        await store.loadPreview(id)
      }
      reading = false
    }
    .nessaPhotoPresentation(
      isPresented: Binding(get: { photo != nil }, set: { if !$0 { photo = nil } })
    ) {
      if let photo { PhotoPreview(data: photo) }
    }
  }

  /// A picture opens full screen, as in the chat; a file opens the chat it came from.
  private func open(_ artifact: ProjectArtifact) {
    switch artifact.artifact.content {
    case .image(let image):
      Task {
        let data = await store.imageData(for: image)
        photo = data
      }
    case .file:
      onOpenChat(artifact.conversationID)
    }
  }
}
