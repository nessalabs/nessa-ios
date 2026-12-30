import NessaDesignSystem
import SwiftUI

/// One artifact, shown whole, with its versions and the chat it came from.
struct ArtifactScreen: View {
  let context: WorkContext
  let id: String
  /// The chat it came from, which a change is asked of.
  let chat: String?
  /// Newest first.
  @State private var versions: Loaded<[LibraryArtifact]> = .loading
  /// An older version being looked at; the newest otherwise, also once a newer one arrives.
  @State private var chosen: Int?
  @State private var files = FilePreviewLoader()
  /// The content `files` was asked for.
  @State private var opened: String?
  @State private var sharing: SharedFile?
  @Environment(\.nessaScreenPlacement) private var column

  private var artifact: LibraryArtifact? {
    guard let versions = versions.value else { return nil }
    return versions.first { $0.version == chosen } ?? versions.first
  }

  var body: some View {
    let artifact = artifact
    WorkScreen(
      title: artifact?.title ?? "Artifact", detail: artifact.map(detail),
      actions: artifact.map(actions) ?? []
    ) {
      LoadedView(state: versions, retry: { Task { await read() } }) { _ in
        if let artifact {
          ArtifactContent(artifact: artifact, files: files, retry: { open(artifact) }) {
            share(artifact)
          }
          .id(artifact.digest)
        }
      }
    } foot: {
      if let artifact, let chat {
        WorkAskBar(
          context: context, chat: chat, placeholder: "Ask for a change",
          lead: ArtifactCopy.lead(artifact))
      }
    }
    .task(id: context.store.connectionRevision) { await read() }
    .onChange(of: artifact?.digest, initial: true) {
      if let artifact, opened != artifact.digest { open(artifact) }
    }
    .onDisappear { files.cancelFetch() }
    .onAppear {
      // A fetch that leaving had stopped goes on.
      if let artifact, files.preview == nil, files.opening == nil { open(artifact) }
    }
    .sheet(item: $sharing) { ShareSheet(file: $0) }
  }

  private func detail(_ artifact: LibraryArtifact) -> String {
    let age = ArtifactCopy.age(artifact.recordedAtMs)
    return artifact.version == versions.value?.first?.version
      ? age : "Version \(artifact.version), \(age)"
  }

  private func read() async {
    do {
      guard let port = context.work.artifacts else { throw WorkRefusal.notOffered }
      let first = versions.value == nil
      versions = .ready(try await port.versions(of: id))
      // Only the recent order hangs on it, so nothing is said when it fails.
      if first { try? await port.markOpened(id) }
    } catch {
      if !Task.isCancelled, versions.value == nil { versions = .failed(reason(error)) }
    }
  }
  private func reason(_ error: any Error) -> String {
    (error as? WorkRefusal)?.code == "artifact_not_found"
      ? "This artifact is no longer on your computer." : WorkCopy.reason(error)
  }

  private func open(_ artifact: LibraryArtifact) {
    opened = artifact.digest
    files.cancel()
    guard let port = context.work.artifacts, let key = FilePreviewCache.key(digest: artifact.digest)
    else { return }
    files.open(
      id: artifact.digest, key: key, name: artifact.name, mimeType: artifact.mediaType,
      size: artifact.size
    ) { sink in
      try await port.read(artifact, into: sink)
    }
  }

  // MARK: - Actions

  private func actions(_ artifact: LibraryArtifact) -> [NessaAction] {
    let chat = chat.map { chat in
      NessaAction("Open the chat", icon: .chat) { context.openChat(chat) }
    }
    let share = NessaAction("Share", icon: .link, enabled: files.preview != nil) {
      self.share(artifact)
    }
    let versions = versionActions(artifact)
    if column == .detail {
      return [chat, share, versions.isEmpty ? nil : NessaAction("Versions", icon: .more, menu: versions)]
        .compactMap(\.self)
    }
    return [NessaAction("More", icon: .more, menu: [chat, share].compactMap(\.self) + versions)]
  }

  private func versionActions(_ artifact: LibraryArtifact) -> [NessaAction] {
    guard let versions = versions.value, versions.count > 1 else { return [] }
    return versions.map { version in
      NessaAction(
        "Version \(version.version), \(ArtifactCopy.age(version.recordedAtMs))", icon: .file,
        chosen: version.version == artifact.version
      ) {
        chosen = version.version == versions.first?.version ? nil : version.version
      }
    }
  }

  private func share(_ artifact: LibraryArtifact) {
    if let url = files.preview { sharing = SharedFile(url: url) }
  }
}
