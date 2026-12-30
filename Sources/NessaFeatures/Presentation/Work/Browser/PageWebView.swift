import SwiftUI
import WebKit

/// The model's web view on screen. It stands in a holder of its own: the same web view can be
/// shown by the next screen before this one is taken down.
#if os(iOS)
  struct PageWebView: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ holder: UIView, context: Context) {
      guard view.superview !== holder else { return }
      holder.subviews.forEach { $0.removeFromSuperview() }
      view.frame = holder.bounds
      view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      holder.addSubview(view)
    }
  }
#else
  struct PageWebView: NSViewRepresentable {
    let view: WKWebView
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ holder: NSView, context: Context) {
      guard view.superview !== holder else { return }
      holder.subviews.forEach { $0.removeFromSuperview() }
      view.frame = holder.bounds
      view.autoresizingMask = [.width, .height]
      holder.addSubview(view)
    }
  }
#endif
