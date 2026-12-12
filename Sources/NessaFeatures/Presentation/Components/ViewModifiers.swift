import NessaDesignSystem
import SwiftUI

#if canImport(UIKit)
  import UIKit
#endif

extension View {
  /// A tap here puts the keyboard away, wherever its field is: the field's own focus lives in
  /// the composer, which this view can't reach. Simultaneous, so whatever was tapped (a button,
  /// a bubble) still answers it too.
  @ViewBuilder
  func nessaTapDismissesKeyboard() -> some View {
    #if os(iOS)
      self.simultaneousGesture(TapGesture().onEnded { NessaKeyboard.dismiss() })
    #else
      self
    #endif
  }

  /// Keeps the back button a bare chevron: screens now carry navigation titles for the back
  /// button's long-press history menu, and without this the button would read "< Home" or
  /// "< chat name" below iOS 26. The editor role is applied both to a stack's root and to every
  /// pushed screen, so the chevron holds whichever screen the system reads the role from.
  /// Every screen draws its own title (a principal item or `BarTitle`), so the role's leading
  /// system title never shows.
  @ViewBuilder
  func nessaChevronBackButton() -> some View {
    #if os(iOS)
      self.toolbarRole(.editor)
    #else
      self
    #endif
  }

  @ViewBuilder
  func nessaInlineNavigationTitle() -> some View {
    #if os(iOS)
      self.navigationBarTitleDisplayMode(.inline)
    #else
      self
    #endif
  }
}
