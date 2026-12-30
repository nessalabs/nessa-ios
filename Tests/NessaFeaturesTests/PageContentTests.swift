import CoreGraphics
import NessaDesignSystem
import SwiftUI
import Testing

/// A page whose content is still nothing has to be there all the same: its title, its ground and
/// the task that brings the content hang on it.
@MainActor @Test func aPageStandsWhileItsContentIsStillNothing() throws {
  let nothing: Text? = nil
  // In a stack, as in the app, what holds no view takes all that hangs on it along.
  let page = VStack { nothing.nessaFillsPage().background(.red) }.frame(width: 20, height: 20)
  let picture = try #require(ImageRenderer(content: page).cgImage)
  var pixel = [UInt8](repeating: 0, count: 4)
  let context = try #require(
    CGContext(
      data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
  context.draw(picture, in: CGRect(x: 0, y: 0, width: 1, height: 1))
  // The frame alone gives a picture of this size; only a page that is there has its ground.
  #expect(pixel[3] == 255)
}
