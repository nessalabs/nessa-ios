import SwiftUI

/// The computer's pages in a list, and one of them opened on the phone.
public enum BrowserStyle {
  public static let markLetter = Font.system(size: 17, weight: .semibold)
  public static let markInk = Color.white
  public static let localMark = Color(hex: 0x3A3A3D)
  /// Under a site's own icon, many of which are dark marks on nothing.
  public static let iconGround = Color(hex: 0xF4F4F5)
  /// How much of the tile such a mark takes; a full square takes all of it.
  public static let markShare: CGFloat = 0.62
  /// The colors sites are told apart by.
  public static let marks = [
    Color(hex: 0x2F6FDE), Color(hex: 0x2E7D6B), Color(hex: 0x7A52C7), Color(hex: 0x4B4B50),
    Color(hex: 0xB0563A), Color(hex: 0x3C7F93),
  ]
  public static let pageRadius: CGFloat = NessaRadius.card
  public static let pageGround = NessaColor.surface
  public static let barHeight: CGFloat = 46
  public static let progressHeight: CGFloat = 2
  public static let progressInk = NessaColor.accentInk
}
