import SwiftUI

/// A small drawing as a picture, for where only a picture is taken: the system's tab bar, or
/// inside a line of words. Each is drawn once.
@MainActor enum NessaPicture {
  #if canImport(UIKit)
    private static var drawn: [AnyHashable: UIImage] = [:]
  #else
    private static var drawn: [AnyHashable: NSImage] = [:]
  #endif

  static func of<Content: View>(
    _ key: some Hashable, template: Bool = false, @ViewBuilder content: () -> Content
  ) -> Image? {
    let key = AnyHashable(key)
    if drawn[key] == nil {
      let renderer = ImageRenderer(content: content())
      // The sharpest screen; the others scale it down.
      renderer.scale = 3
      #if canImport(UIKit)
        // A menu asks the picture itself whether it takes the menu's color.
        drawn[key] =
          template ? renderer.uiImage?.withRenderingMode(.alwaysTemplate) : renderer.uiImage
      #else
        drawn[key] = renderer.nsImage
      #endif
    }
    #if canImport(UIKit)
      return drawn[key].map { Image(uiImage: $0) }
    #else
      return drawn[key].map { Image(nsImage: $0) }
    #endif
  }
}
