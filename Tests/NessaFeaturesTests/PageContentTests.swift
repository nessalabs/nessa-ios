import NessaDesignSystem
import SwiftUI
import Testing

/// A page whose content is still nothing has to be there all the same: its title, its ground and
/// the task that brings the content hang on it.
@MainActor @Test func aPageStandsWhileItsContentIsStillNothing() {
  let nothing: Text? = nil
  let page = nothing.nessaFillsPage().background(.red).frame(width: 20, height: 20)
  #expect(ImageRenderer(content: page).cgImage?.width == 20)
}
