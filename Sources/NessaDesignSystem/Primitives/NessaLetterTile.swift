import SwiftUI

/// A project's mark: the first letter of its name on a small gray tile, or an icon where there
/// is no name to take one from.
public struct NessaLetterTile: View {
  private let name: String
  private let icon: NessaIconName?
  private let size: CGFloat

  public init(_ name: String, icon: NessaIconName? = nil, size: CGFloat = 20) {
    self.name = name
    self.icon = icon
    self.size = size
  }

  public var body: some View {
    Group {
      if let icon {
        NessaIcon(icon, size: size * NessaLetterTileStyle.icon)
      } else {
        Text(name.prefix(1).uppercased())
          .font(.system(size: size * NessaLetterTileStyle.letter, weight: .semibold))
          // The tile keeps its size, and so does its letter.
          .dynamicTypeSize(.large)
      }
    }
    .foregroundStyle(NessaColor.ink)
    .frame(width: size, height: size)
    .background(
      NessaColor.control,
      in: RoundedRectangle(
        cornerRadius: size * NessaLetterTileStyle.radius, style: .continuous))
    .accessibilityHidden(true)
  }
}

private enum NessaLetterTileStyle {
  static let letter: CGFloat = 0.5
  static let icon: CGFloat = 0.6
  static let radius: CGFloat = 0.27
}

#Preview("LetterTile — Dark") {
  HStack(spacing: NessaSpacing.sm) {
    NessaLetterTile("Desktop app")
    NessaLetterTile("Not in a project", icon: .chat)
    NessaLetterTile("Gateway", size: 36)
  }
  .padding(NessaSpacing.lg)
  .background(NessaColor.ground)
  .preferredColorScheme(.dark)
}
