import NessaDesignSystem
import SwiftUI

/// Every artifact a project's chats hold, newest first under "This week" and "Earlier". The
/// gateway has no project-wide artifacts query, so the page reads the project's chats itself:
/// only while it is shown and on top, a few at a time, through the computer's own store, which
/// keeps what it read until the chat changes again.
struct ProjectArtifactsView: View {
  /// The computer's store the project lives on.
  var store: MessagesViewModel
  /// Shown rather than kept alive behind another pill: only a shown page watches chats.
  let active: Bool
  /// Opens the chat an artifact came from, by its raw id ("Show in Chat").
  let onOpenChat: (String) -> Void
  @State private var model: ProjectArtifactsModel
  /// No screen is pushed over the page.
  @State private var onTop = false
  /// The picture being fetched to open; one artifact at a time, files included.
  @State private var opening: String?
  @State private var photo: Data?
  @State private var photoFailed = false
  /// The file being fetched to show, and the copy shown.
  @State private var files = FilePreviewLoader()

  init(
    store: MessagesViewModel, channel: NessaChannel, active: Bool,
    onOpenChat: @escaping (String) -> Void
  ) {
    self.store = store
    self.active = active
    self.onOpenChat = onOpenChat
    _model = State(initialValue: ProjectArtifactsModel(store: store, channel: channel))
  }

  var body: some View {
    let watching = active && onTop
    // Read only while watching, so a hidden or covered page doesn't follow the store at all.
    let chats = watching ? model.currentChats() : nil

    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        if model.sections.isEmpty {
          emptyState
            .frame(maxWidth: .infinity)
            .padding(.vertical, NessaSpacing.xl)
        } else {
          ForEach(model.sections) { section in
            Text(section.period.rawValue)
              .font(MessagesStyle.sidebarSection)
              .foregroundStyle(MessagesStyle.secondary)
              .padding(.top, ArtifactsStyle.sectionGap)
              .padding(.bottom, NessaSpacing.xxs)
              .accessibilityAddTraits(.isHeader)
            ForEach(section.artifacts) { artifact in
              row(artifact)
                .contextMenu {
                  Button {
                    onOpenChat(artifact.conversationID)
                  } label: {
                    Label("Show in Chat", systemImage: "bubble.left.and.bubble.right")
                  }
                }
            }
          }
        }
      }
      .padding(.horizontal, MessagesStyle.horizontal)
      .padding(.bottom, NessaSpacing.xl)
    }
    .messagesScrollEdges()
    .messagesAmbientGround()
    .onAppear { onTop = true }
    .onDisappear { onTop = false }
    .onChange(of: chats, initial: true) { _, chats in
      if let chats { model.update(chats) }
    }
    .onChange(of: watching, initial: true) { _, watching in
      if watching { model.reads.resume() } else { model.reads.pause() }
    }
    .nessaPhotoPresentation(
      isPresented: Binding(get: { photo != nil }, set: { if !$0 { photo = nil } })
    ) {
      if let photo { PhotoPreview(data: photo) }
    }
    .filePreview(files)
    .alert("Couldn’t open the picture", isPresented: $photoFailed) {
      Button("OK", role: .cancel) {}
    } message: {
      Text("It couldn’t be fetched from your Mac. Try again in a moment.")
    }
  }

  @ViewBuilder private var emptyState: some View {
    if model.reads.busy {
      ProgressView().tint(MessagesStyle.secondary)
    } else if !store.connected {
      VStack(spacing: NessaSpacing.xxs) {
        Text("Can’t load artifacts")
          .font(MessagesStyle.title)
          .foregroundStyle(MessagesStyle.foreground)
        Text("Connect to your Mac to see them here.")
          .font(MessagesStyle.preview)
          .foregroundStyle(MessagesStyle.secondary)
      }
      .multilineTextAlignment(.center)
    } else {
      Text("No artifacts yet")
        .font(MessagesStyle.body)
        .foregroundStyle(MessagesStyle.secondary)
    }
  }

  /// A row that opens its artifact; a linked file, whose bytes the phone can't have, is only
  /// listed, as in the chat.
  @ViewBuilder private func row(_ artifact: ProjectArtifact) -> some View {
    if case .file(let file) = artifact.artifact.content, !FilePreviewLoader.canOpen(file) {
      ProjectArtifactRow(artifact: artifact)
    } else {
      let busy = opening ?? files.opening
      Button { open(artifact) } label: {
        ProjectArtifactRow(
          artifact: artifact, opening: busy == artifact.id,
          progress: files.opening == artifact.id ? files.progress : nil)
      }
      .buttonStyle(.nessaPress)
      .disabled(busy != nil && busy != artifact.id)
    }
  }

  /// A picture opens full screen, as in the chat; a file is fetched and shown in the text viewer or Quick Look.
  private func open(_ artifact: ProjectArtifact) {
    guard opening == nil, files.opening == nil else { return }
    switch artifact.artifact.content {
    case .image(let image):
      opening = artifact.id
      Task {
        let data = await store.imageData(for: image)
        opening = nil
        if let data { photo = data } else { photoFailed = true }
      }
    case .file(let file):
      files.open(file, id: artifact.id, conversationID: artifact.conversationID, from: store)
    }
  }
}
