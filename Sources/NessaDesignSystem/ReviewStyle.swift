import SwiftUI

/// Reviewing changes: the reviewed mark, the guide's page, and a note under its lines.
public enum ReviewStyle {
  public static let mark: CGFloat = 24
  public static let markIcon: CGFloat = 15
  public static let markStroke: CGFloat = 2.2
  public static let markRing: CGFloat = 1.5
  public static let markRingInk = WorkStyle.faintInk
  public static let rowHeight: CGFloat = 48
  public static let rowTitle = Font.system(.callout)
  public static let folderGap: CGFloat = 14
  public static let tabGap: CGFloat = 22
  public static let tab = Font.system(.callout)
  public static let chosenTab = Font.system(.callout, weight: .semibold)
  public static let guideTitle = Font.system(.title2, weight: .semibold)
  public static let guideText = Font.system(.callout)
  public static let guideLineSpacing: CGFloat = 4
  public static let bullet: CGFloat = 4
  /// How far a note stands in from the numbers' edge.
  public static let noteLeading: CGFloat = 40
  public static let noteRadius: CGFloat = NessaRadius.card
  public static let noteButtonHeight: CGFloat = 36
  public static let noteText = Font.system(.subheadline)
  public static let quote = Font.system(.caption, design: .monospaced)
  public static let messageRadius: CGFloat = 23
}

/// Whether something was reviewed: a filled check, or an open circle to tap.
public struct ReviewedMark: View {
  private let reviewed: Bool
  @ScaledMetric(relativeTo: .callout) private var scale = 1.0
  public init(_ reviewed: Bool) { self.reviewed = reviewed }
  public var body: some View {
    let size = ReviewStyle.mark * min(scale, 1.5)
    ZStack {
      Circle().strokeBorder(ReviewStyle.markRingInk, lineWidth: ReviewStyle.markRing)
        .opacity(reviewed ? 0 : 1)
      Circle().fill(NessaColor.ink).opacity(reviewed ? 1 : 0)
      if reviewed {
        NessaIcon(.check, size: size * ReviewStyle.markIcon / ReviewStyle.mark, weight: ReviewStyle.markStroke)
          .foregroundStyle(NessaColor.ground)
          .transition(.scale(scale: 0.5).combined(with: .opacity))
      }
    }
    .frame(width: size, height: size)
  }
}

/// The round button beside a screen's wide one.
public struct WorkRoundButtonStyle: ButtonStyle {
  private let lit: Bool
  @Environment(\.isEnabled) private var enabled
  public init(lit: Bool = false) { self.lit = lit }
  public func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .foregroundStyle(lit ? NessaColor.ground : WorkStyle.ink)
      .frame(width: WorkStyle.buttonHeight, height: WorkStyle.buttonHeight)
      .background(lit ? NessaColor.ink : NessaColor.control, in: Circle())
      .opacity(enabled ? (configuration.isPressed ? NessaMotion.pressOpacity : 1) : NessaMotion.disabledOpacity)
      .animation(NessaMotion.press, value: configuration.isPressed)
      .contentShape(Circle())
  }
}
