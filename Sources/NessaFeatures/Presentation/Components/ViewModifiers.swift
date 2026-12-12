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

  @ViewBuilder
  func nessaInlineNavigationTitle() -> some View {
    #if os(iOS)
      self.navigationBarTitleDisplayMode(.inline)
    #else
      self
    #endif
  }
}
