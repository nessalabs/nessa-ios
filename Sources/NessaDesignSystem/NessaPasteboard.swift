import SwiftUI

/// The device's clipboard, as text.
@MainActor public enum NessaPasteboard {
  public static var text: String? {
    #if os(iOS)
      UIPasteboard.general.string
    #else
      NSPasteboard.general.string(forType: .string)
    #endif
  }

  public static func copy(_ text: String) {
    #if os(iOS)
      UIPasteboard.general.string = text
    #else
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
    #endif
  }
}
