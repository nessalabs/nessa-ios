import Foundation
import NessaWorkCard

/// The card of working chats on the Lock Screen.
@MainActor public protocol WorkCardShowing: AnyObject {
  /// Whether the person can see it: the phone may not offer it, and they may have put it away.
  var shown: Bool { get }
  /// Puts it up, or changes it; what it says holds until `until`. `ringing` lights the screen
  /// with a title and words. A card can only be put up while the app is on screen.
  func show(_ card: WorkCard, until: Date, ringing: (title: String, words: String)?)
  /// Takes it down; with a last card it stays a while for the person to see.
  func end(leaving card: WorkCard?)
  /// Returns once the phone has all of it.
  func settled() async
}

/// Where there is no Lock Screen: tests, and the Mac the package is built on.
@MainActor final class NoWorkCard: WorkCardShowing {
  let shown = false
  func show(_ card: WorkCard, until: Date, ringing: (title: String, words: String)?) {}
  func end(leaving card: WorkCard?) {}
  func settled() async {}
}
