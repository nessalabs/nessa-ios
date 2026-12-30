import SwiftUI

/// A project's artifacts: pictures of the things themselves, two beside each other, each over
/// its name and age.
public enum ArtifactsStyle {
  public static let picture: CGFloat = 112
  /// In an opened Duo's narrower list.
  public static let smallPicture: CGFloat = 80
  /// Alone in its row, at the largest text sizes.
  public static let widePicture: CGFloat = 180
  public static let pictureRadius: CGFloat = NessaRadius.row
  /// The light ring around the one open beside the list, and its distance from the picture.
  public static let ring: CGFloat = 2
  public static let ringInk = NessaColor.ink
  public static let columnGap: CGFloat = NessaSpacing.sm
  public static let rowGap: CGFloat = NessaSpacing.md
  public static let nameGap: CGFloat = 7
  public static let nameInset: CGFloat = 2
  public static let title = Font.system(.subheadline, weight: .medium)
  public static let detail = Font.system(.footnote)
  /// The words that choose what is listed, each opening a menu.
  public static let choice = Font.system(.subheadline)
  public static let choiceGap: CGFloat = 20
  public static let choiceMark: CGFloat = 15
}

/// A drawing that says what sort of thing an artifact is, where there is no picture of the thing
/// itself. Drawn on 160 by 110 points and filling whatever it is given.
public struct ArtifactArt: View {
  public enum Scene: Sendable { case chart, sheet, page, photo, deck, grid, code, film, sound, box }
  private let scene: Scene
  public init(_ scene: Scene) { self.scene = scene }

  public var body: some View {
    Canvas { context, size in
      let scale = max(size.width / 160, size.height / 110)
      context.translateBy(
        x: (size.width - 160 * scale) / 2, y: (size.height - 110 * scale) / 2)
      context.scaleBy(x: scale, y: scale)
      Pen(context: context).draw(scene)
    }
    .background(scene == .photo ? Ink.night : scene == .chart ? Ink.dim : Ink.ground)
    .accessibilityHidden(true)
  }

  private enum Ink {
    static let ground = Color(hex: 0x262628)
    static let dim = Color(hex: 0x1C1C1E)
    static let dark = Color(hex: 0x0A0A0A)
    static let part = Color(hex: 0x3A3A3D)
    static let gray = Color(hex: 0x8E8E93)
    static let light = Color(hex: 0xFAFAFA)
    static let blue = Color(hex: 0x5AAAFF)
    static let paper = Color(hex: 0xF4F4F5)
    static let paperInk = Color(hex: 0x27272A)
    static let paperLine = Color(hex: 0xB4B4BB)
    static let cream = Color(hex: 0xECE7DD)
    static let creamLine = Color(hex: 0x8B867B)
    static let clay = Color(hex: 0xCB6846)
    static let night = Color(hex: 0x1D2C44)
    static let moon = Color(hex: 0xF0E3C2)
    static let far = Color(hex: 0x33506E)
    static let near = Color(hex: 0x162233)
    static let green = Color(hex: 0x57C27A)
  }

  private struct Pen {
    let context: GraphicsContext

    func box(
      _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ ink: Color,
      radius: CGFloat = 3
    ) {
      context.fill(
        Path(
          roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: radius,
          style: .continuous), with: .color(ink))
    }
    func disc(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ ink: Color) {
      context.fill(
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
        with: .color(ink))
    }
    func ridge(_ points: [(CGFloat, CGFloat)], _ ink: Color) {
      var path = Path()
      path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
      path.closeSubpath()
      context.fill(path, with: .color(ink))
    }

    func draw(_ scene: Scene) {
      switch scene {
      case .chart:
        box(18, 16, 46, 6, Ink.gray)
        for (index, height) in [22, 30, 26, 41, 37, 52, 48, 60].enumerated() {
          box(
            CGFloat(20 + index * 16), CGFloat(92 - height), 9, CGFloat(height),
            index < 7 ? Ink.blue : Ink.light)
        }
      case .sheet:
        box(34, 16, 92, 110, Ink.paper, radius: 5)
        box(46, 30, 48, 7, Ink.paperInk)
        for (index, width) in [66, 60, 68, 44, 64, 58, 30].enumerated() {
          box(46, CGFloat(46 + index * 9), CGFloat(width), 3.5, Ink.paperLine, radius: 1.7)
        }
      case .page:
        box(14, 18, 132, 110, Ink.dark, radius: 6)
        for (x, width) in [(20, 24), (48, 45), (97, 44)] as [(CGFloat, CGFloat)] {
          box(x, 30, width, 80, Ink.dim)
        }
      case .photo:
        disc(118, 28, 10, Ink.moon)
        ridge([(0, 82), (34, 50), (60, 74), (90, 36), (160, 96), (160, 110), (0, 110)], Ink.far)
        ridge(
          [(0, 96), (46, 74), (86, 92), (120, 76), (160, 96), (160, 110), (0, 110)], Ink.near)
      case .deck:
        box(20, 22, 120, 68, Ink.cream, radius: 5)
        box(34, 38, 64, 9, Ink.paperInk)
        box(34, 54, 42, 5, Ink.creamLine)
        disc(116, 62, 13, Ink.clay)
      case .grid:
        box(24, 18, 112, 110, Ink.paper, radius: 5)
        for row in 0..<7 {
          for column in 0..<3 {
            box(
              CGFloat(34 + column * 33), CGFloat(30 + row * 12), column == 0 ? 26 : 20, 4,
              row == 0 ? Ink.paperInk : column == 0 ? Ink.paperLine : Ink.green.opacity(0.55),
              radius: 2)
          }
        }
      case .code:
        box(20, 18, 120, 110, Ink.dark, radius: 6)
        let lines: [(CGFloat, CGFloat, Color)] = [
          (0, 34, Ink.blue), (10, 58, Ink.gray), (10, 44, Ink.green), (20, 50, Ink.gray),
          (20, 30, Ink.clay), (10, 24, Ink.gray), (0, 12, Ink.blue),
        ]
        for (index, line) in lines.enumerated() {
          box(32 + line.0, CGFloat(31 + index * 11), line.1, 4, line.2, radius: 2)
        }
      case .film:
        box(24, 22, 112, 66, Ink.dark, radius: 6)
        ridge([(72, 42), (72, 68), (94, 55)], Ink.light)
      case .sound:
        for (index, height) in [14, 30, 52, 38, 64, 44, 26, 48, 34, 16].enumerated() {
          box(
            CGFloat(33 + index * 10), 55 - CGFloat(height) / 2, 4, CGFloat(height),
            index < 5 ? Ink.blue : Ink.gray, radius: 2)
        }
      case .box:
        box(54, 24, 52, 62, Ink.part, radius: 6)
        for (index, width) in [28, 34, 20].enumerated() {
          box(63, CGFloat(42 + index * 11), CGFloat(width), 4, Ink.gray, radius: 2)
        }
      }
    }
  }
}
