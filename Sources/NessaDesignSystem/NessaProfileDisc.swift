import SwiftUI

/// The person's own disc at the sidebar's foot: a clean dark circle with a
/// subtle person silhouette and hairline rim.
public struct NessaProfileDisc: View {
  private let size: CGFloat
  public init(size: CGFloat) { self.size = size }

  public var body: some View {
    ZStack {
      Circle()
        .fill(
          LinearGradient(
            colors: [NessaColor.muted, NessaColor.card],
            startPoint: .top,
            endPoint: .bottom
          )
        )
      Image(systemName: "person.fill")
        .font(.system(size: size * 0.42, weight: .medium))
        .foregroundStyle(NessaColor.foreground.opacity(0.85))
    }
    .frame(width: size, height: size)
    .clipShape(Circle())
    .overlay(Circle().strokeBorder(NessaColor.hairline, lineWidth: 0.75))
    .accessibilityHidden(true)
  }
}
