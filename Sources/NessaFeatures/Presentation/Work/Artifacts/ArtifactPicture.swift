import NessaDesignSystem
import SwiftUI

/// The drawing of an artifact's kind, or for an image the image itself once it is here.
struct ArtifactPicture: View {
  let artifact: LibraryArtifact
  let port: (any ArtifactsGateway)?
  @State private var picture: CGImage?

  var body: some View {
    // The picture fills the space it is given and never sets it.
    Color.clear
      .overlay {
        if let picture {
          Image(decorative: picture, scale: 1).resizable().scaledToFill()
            .transition(.opacity)
        } else {
          ArtifactArt(ArtifactCopy.art(artifact.kind))
        }
      }
      .clipped()
      .task(id: artifact.digest) {
        guard artifact.kind == .image else { return picture = nil }
        if let kept = ArtifactPictures.shared.kept(artifact) { return picture = kept }
        picture = nil
        let read = await ArtifactPictures.shared.picture(of: artifact, from: port)
        guard !Task.isCancelled, let read else { return }
        withAnimation(NessaMotion.standard()) { picture = read }
      }
  }
}

/// Small pictures of images, drawn once for each content and kept while there is memory.
@MainActor final class ArtifactPictures {
  static let shared = ArtifactPictures()
  /// An image larger than this is read only when it is opened.
  static let largest = 4 * 1024 * 1024
  /// As wide as one alone in its row, on the sharpest screen.
  private static let pixels = 1_100
  private final class Held {
    let image: CGImage
    init(_ image: CGImage) { self.image = image }
  }
  private let held = NSCache<NSString, Held>()
  private init() { held.totalCostLimit = 48 * 1024 * 1024 }

  func kept(_ artifact: LibraryArtifact) -> CGImage? {
    held.object(forKey: artifact.digest as NSString)?.image
  }

  func picture(of artifact: LibraryArtifact, from port: (any ArtifactsGateway)?) async -> CGImage? {
    if let kept = kept(artifact) { return kept }
    guard let port, artifact.size <= Self.largest,
      let key = FilePreviewCache.key(digest: artifact.digest)
    else { return nil }
    let cache = FilePreviewCache.shared
    guard
      let lease = try? await cache.download(
        key, name: artifact.name, mimeType: artifact.mediaType, size: artifact.size,
        fetch: { sink in try await port.read(artifact, into: sink) })
    else { return nil }
    let image = await Self.small(lease.url)
    await cache.release(lease)
    if let image {
      held.setObject(
        Held(image), forKey: artifact.digest as NSString, cost: image.bytesPerRow * image.height)
    }
    return image
  }

  @concurrent nonisolated private static func small(_ url: URL) async -> CGImage? {
    guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
    return await PhotoProcessing.thumbnail(data, maximumDimension: pixels)
  }
}
