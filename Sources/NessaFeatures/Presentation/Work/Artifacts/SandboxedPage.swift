import NessaDesignSystem
import SwiftUI
import WebKit

/// A page an agent wrote, once it has drawn itself.
struct AgentPage: View {
  let document: String
  @State private var drawn = false

  var body: some View {
    SandboxedPage(document: document) { drawn = true }
      .overlay {
        if !drawn {
          ProgressView().tint(WorkStyle.quietInk).nessaEntrance(delay: NessaMotion.slow)
        }
      }
  }
}

/// A page an agent wrote, running with no network, no stored data and no way to go elsewhere:
/// the desktop's rule for the same pages. A link the person taps opens in their browser.
@MainActor struct SandboxedPage {
  let document: String
  let onDrawn: () -> Void
  @Environment(\.openURL) private var openURL

  init(document: String, onDrawn: @escaping () -> Void) {
    self.document = document
    self.onDrawn = onDrawn
  }

  nonisolated private static let policy = [
    "default-src 'none'", "script-src 'unsafe-inline'", "style-src 'unsafe-inline'",
    "connect-src 'none'", "img-src data: blob:", "font-src data:", "media-src data: blob:",
    "frame-src 'none'", "object-src 'none'", "base-uri 'none'", "form-action 'none'",
  ].joined(separator: "; ")

  /// The page with the rule before anything of its own. Its width is the screen's unless it
  /// says otherwise.
  nonisolated static func document(page: Data) -> String {
    head + String(decoding: page, as: UTF8.self)
  }
  /// A drawing on its own, as large as fits.
  nonisolated static func document(drawing: Data) -> String {
    head
      + """
      <style>html,body{height:100%;margin:0;background:#0A0A0A}\
      body{display:flex;align-items:center;justify-content:center}\
      img{width:100%;max-height:100%;object-fit:contain}</style>\
      <img alt="" src="data:image/svg+xml;base64,\(drawing.base64EncodedString())">
      """
  }
  nonisolated private static var head: String {
    "<!doctype html><meta charset=\"utf-8\">"
      + "<meta http-equiv=\"Content-Security-Policy\" content=\"\(policy)\">"
      + "<meta name=\"viewport\" content=\"width=device-width\">"
  }

  /// Links that may leave the page: only ones a browser or the mail app takes.
  nonisolated static func opens(_ url: URL) -> Bool {
    ["http", "https", "mailto"].contains(url.scheme?.lowercased())
  }

  @MainActor private func make(_ coordinator: Coordinator) -> WKWebView {
    let settings = WKWebViewConfiguration()
    settings.websiteDataStore = .nonPersistent()
    #if os(iOS)
      settings.allowsInlineMediaPlayback = true
    #endif
    let view = WKWebView(frame: .zero, configuration: settings)
    view.navigationDelegate = coordinator
    view.uiDelegate = coordinator
    #if os(iOS)
      // Dark until the page has painted, so it doesn't open with a white flash.
      view.isOpaque = false
      view.backgroundColor = .clear
      view.alpha = 0
    #endif
    return view
  }
  @MainActor private func show(in view: WKWebView, _ coordinator: Coordinator) {
    coordinator.open = { openURL($0) }
    coordinator.drawn = onDrawn
    guard coordinator.shown != document else { return }
    coordinator.shown = document
    view.loadHTMLString(document, baseURL: nil)
  }

  func makeCoordinator() -> Coordinator { Coordinator() }

  @MainActor final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
    var shown: String?
    var open: (URL) -> Void = { _ in }
    var drawn: () -> Void = {}

    func webView(
      _ webView: WKWebView, decidePolicyFor action: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
      guard let url = action.request.url else { return .cancel }
      // The document itself, and places within it.
      if url.scheme == "about" { return .allow }
      if action.navigationType == .linkActivated, SandboxedPage.opens(url) { open(url) }
      return .cancel
    }
    func webView(
      _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
      for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
      if action.navigationType == .linkActivated, let url = action.request.url,
        SandboxedPage.opens(url)
      {
        open(url)
      }
      return nil
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
      drawn()
      #if os(iOS)
        // A page that sets no ground of its own expects paper under it.
        webView.isOpaque = true
        webView.backgroundColor = .white
        UIView.animate(withDuration: NessaMotion.slow) { webView.alpha = 1 }
      #endif
    }
    /// The page's own process was ended to save memory: start it again.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
      if let shown { webView.loadHTMLString(shown, baseURL: nil) }
    }
  }
}

#if os(iOS)
  extension SandboxedPage: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { make(context.coordinator) }
    func updateUIView(_ view: WKWebView, context: Context) { show(in: view, context.coordinator) }
  }
#else
  extension SandboxedPage: NSViewRepresentable {
    func makeNSView(context: Context) -> WKWebView { make(context.coordinator) }
    func updateNSView(_ view: WKWebView, context: Context) { show(in: view, context.coordinator) }
  }
#endif
