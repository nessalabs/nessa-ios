import NessaDesignSystem
import QuickLook
import SwiftUI

struct SharedFile: Identifiable {
  let url: URL
  var id: URL { url }
}

#if os(iOS)
  /// A document, film or recording shown by the system inside a screen, not over it.
  struct DocumentPreview: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(url) }
    func makeUIViewController(context: Context) -> QLPreviewController {
      let preview = QLPreviewController()
      preview.dataSource = context.coordinator
      return preview
    }
    func updateUIViewController(_ preview: QLPreviewController, context: Context) {
      guard context.coordinator.url != url else { return }
      context.coordinator.url = url
      preview.reloadData()
    }

    @MainActor final class Coordinator: NSObject, @preconcurrency QLPreviewControllerDataSource {
      var url: URL
      init(_ url: URL) { self.url = url }
      func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
      func previewController(_ controller: QLPreviewController, previewItemAt index: Int)
        -> any QLPreviewItem
      { url as NSURL }
    }
  }

  /// The system's sheet for handing a file on.
  struct ShareSheet: UIViewControllerRepresentable {
    let file: SharedFile
    func makeUIViewController(context: Context) -> UIActivityViewController {
      UIActivityViewController(activityItems: [file.url], applicationActivities: nil)
    }
    func updateUIViewController(_ sheet: UIActivityViewController, context: Context) {}
  }
#else
  struct DocumentPreview: View {
    let url: URL
    var body: some View { WorkNotice("This is shown on a phone", detail: url.lastPathComponent) }
  }
  struct ShareSheet: View {
    let file: SharedFile
    var body: some View {
      ShareLink(item: file.url) { Text("Share") }.padding(NessaSpacing.xl)
    }
  }
#endif
