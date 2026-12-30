import SwiftUI

/// Nessa's own line icons: one fine stroke on a 24-point grid, round ends, drawn in the
/// current foreground. Used where a system symbol's heavier, generic look would stand out
/// against the quiet ground (the home screen and the sidebar).
public enum NessaIconName: Sendable {
  /// Two lines, the lower one shorter: opens the sidebar.
  case menu
  /// A page with a pen: a new chat.
  case compose
  case plus
  case microphone
  /// A sound wave: talk instead of type.
  case wave
  case chevronDown
  /// Two overlapping speech bubbles: every chat.
  case chats
  /// A channel.
  case hash
  /// Four rounded squares: every agent at a glance.
  case agents
  /// A check inside a circle: pending decisions and approvals.
  case decisions
  /// A project folder.
  case folder
  case pin
  case search
  /// Three lines narrowing downward: filter what a list shows.
  case filter
  /// A circle with a check, as a list of things to do.
  case tasks
  /// A cross: close a sheet.
  case close
  /// An arrow pointing up: send.
  case send
  /// One speech bubble: a chat, or a project's chats.
  case chat
  /// A pull request, and a project's GitHub page.
  case pull
  /// A dot in a circle: an issue.
  case issue
  /// A picture in a frame: artifacts.
  case artifact
  case terminal
  /// A globe: a web page.
  case site
  /// An arrow turning away: work handed to someone.
  case handoff
  /// A plus over a minus: changed code.
  case diff
  case file
  case branch
  case copy
  /// An arrow leaving a box: opens outside the app.
  case link
  case more
  case check
  case chevronRight
  /// Back, inside a page the person is reading.
  case chevronLeft
  case reload
  /// A filled square: stop what runs.
  case stop
  /// A window with its side column: show or hide the sidebar.
  case sidebar
  /// A window in two halves: two things beside each other.
  case split
  case laptop
  /// Three stacked sheets: the steps of one piece of work.
  case layers
  /// A short list with its marks: a chat's details.
  case details
  /// Two arrows away from each other: fill the whole width.
  case expand
  /// Two arrows towards each other: leave the whole width.
  case collapse
  /// The sun coming up: the day at a glance.
  case today
  /// A person's head and shoulders: their settings.
  case person
  /// A question mark in a circle: something waits for an answer.
  case question
}

public struct NessaIcon: View {
  private let name: NessaIconName
  private let size: CGFloat
  private let weight: CGFloat
  public init(_ name: NessaIconName, size: CGFloat = NessaIconStyle.size,
    weight: CGFloat = NessaIconStyle.stroke)
  {
    self.name = name
    self.size = size
    self.weight = weight
  }
  public var body: some View {
    NessaIconShape(name: name)
      .stroke(style: StrokeStyle(lineWidth: weight, lineCap: .round, lineJoin: .round))
      .frame(width: size, height: size)
      // Hit-tested as its square, not as its hairline strokes.
      .contentShape(Rectangle())
      .accessibilityHidden(true)
  }
}

public enum NessaIconStyle {
  public static let size: CGFloat = 22
  /// Leading a list row that names a thing: a file, an issue, a pull request.
  public static let row: CGFloat = 20
  /// Leading a row more quietly, or on a disc.
  public static let mark: CGFloat = 18
  /// Ending a row that opens something.
  public static let chevron: CGFloat = 14
  /// Between the names of a path.
  public static let pathStep: CGFloat = 12
  /// On the 24-point grid; scaled with the icon.
  public static let stroke: CGFloat = 1.4
}

/// The icon's path on a 24×24 grid, scaled to the frame it is given.
struct NessaIconShape: Shape {
  let name: NessaIconName
  func path(in rect: CGRect) -> Path {
    var p = Path()
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
      CGPoint(x: rect.minX + x / 24 * rect.width, y: rect.minY + y / 24 * rect.height)
    }
    func line(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) {
      p.move(to: pt(a.0, a.1))
      p.addLine(to: pt(b.0, b.1))
    }
    let unit = rect.width / 24
    func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) {
      p.addEllipse(
        in: CGRect(
          origin: pt(x - radius, y - radius),
          size: CGSize(width: radius * 2 * unit, height: radius * 2 * unit)))
    }
    func box(
      _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat
    ) {
      p.addRoundedRect(
        in: CGRect(origin: pt(x, y), size: CGSize(width: width * unit, height: height * unit)),
        cornerSize: CGSize(width: radius * unit, height: radius * unit))
    }
    switch name {
    case .menu:
      line((4.5, 9), (19.5, 9))
      line((4.5, 15), (13.5, 15))
    case .compose:
      // The page, open at the top right where the pen comes in.
      p.move(to: pt(20, 12.5))
      p.addLine(to: pt(20, 18))
      p.addQuadCurve(to: pt(18, 20), control: pt(20, 20))
      p.addLine(to: pt(6, 20))
      p.addQuadCurve(to: pt(4, 18), control: pt(4, 20))
      p.addLine(to: pt(4, 6))
      p.addQuadCurve(to: pt(6, 4), control: pt(4, 4))
      p.addLine(to: pt(11.5, 4))
      // The pen.
      p.move(to: pt(17.6, 3.9))
      p.addLine(to: pt(20.1, 6.4))
      p.addLine(to: pt(12.5, 14))
      p.addLine(to: pt(9.5, 14.6))
      p.addLine(to: pt(10.1, 11.6))
      p.closeSubpath()
    case .plus:
      line((12, 5.5), (12, 18.5))
      line((5.5, 12), (18.5, 12))
    case .microphone:
      p.addRoundedRect(
        in: CGRect(origin: pt(9, 3.5), size: CGSize(width: 6 * unit, height: 11 * unit)),
        cornerSize: CGSize(width: 3 * unit, height: 3 * unit))
      p.move(to: pt(5.5, 11.5))
      p.addQuadCurve(to: pt(18.5, 11.5), control: pt(12, 24))
      line((12, 18.2), (12, 20.5))
    case .wave:
      for (x, h) in [(5.0, 2.5), (8.5, 6.0), (12.0, 9.0), (15.5, 5.0), (19.0, 2.0)] {
        line((x, 12 - h), (x, 12 + h))
      }
    case .chevronDown:
      p.move(to: pt(7, 10))
      p.addLine(to: pt(12, 15))
      p.addLine(to: pt(17, 10))
    case .chats:
      p.addRoundedRect(
        in: CGRect(origin: pt(3.5, 4), size: CGSize(width: 12 * unit, height: 9 * unit)),
        cornerSize: CGSize(width: 3 * unit, height: 3 * unit))
      p.move(to: pt(6.5, 13))
      p.addLine(to: pt(5.5, 16))
      p.addLine(to: pt(9.5, 13))
      p.move(to: pt(15.5, 8.5))
      p.addLine(to: pt(17.5, 8.5))
      p.addQuadCurve(to: pt(20.5, 11.5), control: pt(20.5, 8.5))
      p.addLine(to: pt(20.5, 14.5))
      p.addQuadCurve(to: pt(17.5, 17.5), control: pt(20.5, 17.5))
      p.addLine(to: pt(17.5, 20))
      p.addLine(to: pt(14.5, 17.5))
      p.addLine(to: pt(11.5, 17.5))
      p.addQuadCurve(to: pt(9, 15.5), control: pt(9, 17.5))
    case .hash:
      line((10, 4.5), (8, 19.5))
      line((16, 4.5), (14, 19.5))
      line((5, 9.5), (19.5, 9.5))
      line((4.5, 14.5), (19, 14.5))
    case .agents:
      for (x, y) in [(3.5, 3.5), (13.5, 3.5), (3.5, 13.5), (13.5, 13.5)] {
        p.addRoundedRect(
          in: CGRect(origin: pt(CGFloat(x), CGFloat(y)), size: CGSize(width: 7 * unit, height: 7 * unit)),
          cornerSize: CGSize(width: 2 * unit, height: 2 * unit))
      }
    case .decisions:
      p.addEllipse(
        in: CGRect(origin: pt(3.5, 3.5), size: CGSize(width: 17 * unit, height: 17 * unit)))
      p.move(to: pt(8.5, 12.2))
      p.addLine(to: pt(11, 14.8))
      p.addLine(to: pt(15.8, 9.5))
    case .folder:
      p.move(to: pt(3.5, 7))
      p.addQuadCurve(to: pt(5.5, 5), control: pt(3.5, 5))
      p.addLine(to: pt(9.2, 5))
      p.addLine(to: pt(11.2, 7.2))
      p.addLine(to: pt(18.5, 7.2))
      p.addQuadCurve(to: pt(20.5, 9.2), control: pt(20.5, 7.2))
      p.addLine(to: pt(20.5, 17))
      p.addQuadCurve(to: pt(18.5, 19), control: pt(20.5, 19))
      p.addLine(to: pt(5.5, 19))
      p.addQuadCurve(to: pt(3.5, 17), control: pt(3.5, 19))
      p.closeSubpath()
    case .pin:
      p.move(to: pt(9, 4))
      p.addLine(to: pt(15, 4))
      p.move(to: pt(10, 4))
      p.addLine(to: pt(10, 10))
      p.addLine(to: pt(7, 14))
      p.addLine(to: pt(17, 14))
      p.addLine(to: pt(14, 10))
      p.addLine(to: pt(14, 4))
      line((12, 14), (12, 20))
    case .search:
      p.addEllipse(in: CGRect(origin: pt(4.5, 4.5), size: CGSize(width: 11 * unit, height: 11 * unit)))
      line((14, 14), (19.5, 19.5))
    case .filter:
      line((4.5, 7), (19.5, 7))
      line((7.5, 12), (16.5, 12))
      line((10.5, 17), (13.5, 17))
    case .tasks:
      p.addRoundedRect(
        in: CGRect(origin: pt(4, 4), size: CGSize(width: 16 * unit, height: 16 * unit)),
        cornerSize: CGSize(width: 4.5 * unit, height: 4.5 * unit))
      p.move(to: pt(8.5, 12.2))
      p.addLine(to: pt(11, 14.6))
      p.addLine(to: pt(15.6, 9.6))
    case .close:
      line((6.5, 6.5), (17.5, 17.5))
      line((17.5, 6.5), (6.5, 17.5))
    case .send:
      line((12, 19), (12, 5.5))
      p.move(to: pt(6.5, 11))
      p.addLine(to: pt(12, 5.5))
      p.addLine(to: pt(17.5, 11))
    case .chat:
      p.move(to: pt(12, 4.5))
      p.addCurve(to: pt(20.5, 11.7), control1: pt(16.7, 4.5), control2: pt(20.5, 7.7))
      p.addCurve(to: pt(12, 18.9), control1: pt(20.5, 15.7), control2: pt(16.7, 18.9))
      p.addCurve(to: pt(9.1, 18.5), control1: pt(11, 18.9), control2: pt(10, 18.75))
      p.addLine(to: pt(5, 20))
      p.addLine(to: pt(5.9, 16.6))
      p.addCurve(to: pt(3.5, 11.7), control1: pt(4.4, 15.3), control2: pt(3.5, 13.6))
      p.addCurve(to: pt(12, 4.5), control1: pt(3.5, 7.7), control2: pt(7.3, 4.5))
      p.closeSubpath()
    case .pull:
      circle(7, 6, 2.2)
      circle(7, 18, 2.2)
      circle(17, 18, 2.2)
      line((7, 8.2), (7, 15.8))
      p.move(to: pt(17, 15.8))
      p.addLine(to: pt(17, 9.5))
      p.addQuadCurve(to: pt(13.5, 6), control: pt(17, 6))
      p.addLine(to: pt(12, 6))
      p.move(to: pt(14, 3.6))
      p.addLine(to: pt(11.6, 6))
      p.addLine(to: pt(14, 8.4))
    case .issue:
      circle(12, 12, 8)
      circle(12, 12, 0.8)
    case .artifact:
      box(4, 4.5, 16, 15, 3.5)
      p.move(to: pt(4.5, 15.5))
      p.addLine(to: pt(8.5, 11.7))
      p.addLine(to: pt(12, 15))
      p.addLine(to: pt(14.5, 12.8))
      p.addLine(to: pt(19.5, 17))
      circle(15, 9, 1.3)
    case .terminal:
      box(3.5, 5, 17, 14, 3.5)
      p.move(to: pt(7.5, 9.5))
      p.addLine(to: pt(10.5, 12))
      p.addLine(to: pt(7.5, 14.5))
      line((12.5, 15), (16.5, 15))
    case .site:
      circle(12, 12, 8)
      line((4, 12), (20, 12))
      p.move(to: pt(12, 4))
      p.addCurve(to: pt(12, 20), control1: pt(7.6, 8.4), control2: pt(7.6, 15.6))
      p.move(to: pt(12, 4))
      p.addCurve(to: pt(12, 20), control1: pt(16.4, 8.4), control2: pt(16.4, 15.6))
    case .handoff:
      p.move(to: pt(15, 5.5))
      p.addLine(to: pt(20, 10.5))
      p.addLine(to: pt(15, 15.5))
      p.move(to: pt(20, 10.5))
      p.addLine(to: pt(9.5, 10.5))
      p.addCurve(to: pt(4, 16), control1: pt(6.46, 10.5), control2: pt(4, 12.96))
      p.addLine(to: pt(4, 18.5))
    case .details:
      for (y, end) in [(7.0, 20.0), (12.0, 16.5), (17.0, 18.5)] {
        circle(5, y, 0.7)
        line((9.5, y), (end, y))
      }
    case .expand:
      line((13.5, 10.5), (19.5, 4.5))
      p.move(to: pt(14.5, 4.5))
      p.addLine(to: pt(19.5, 4.5))
      p.addLine(to: pt(19.5, 9.5))
      line((10.5, 13.5), (4.5, 19.5))
      p.move(to: pt(4.5, 14.5))
      p.addLine(to: pt(4.5, 19.5))
      p.addLine(to: pt(9.5, 19.5))
    case .collapse:
      line((19.5, 4.5), (13.8, 10.2))
      p.move(to: pt(13.8, 5.2))
      p.addLine(to: pt(13.8, 10.2))
      p.addLine(to: pt(18.8, 10.2))
      line((4.5, 19.5), (10.2, 13.8))
      p.move(to: pt(5.2, 13.8))
      p.addLine(to: pt(10.2, 13.8))
      p.addLine(to: pt(10.2, 18.8))
    case .today:
      p.addArc(
        center: pt(12, 15.6), radius: 5 * unit, startAngle: .degrees(180), endAngle: .degrees(0),
        clockwise: false)
      line((3.5, 15.6), (20.5, 15.6))
      line((7.5, 19.4), (16.5, 19.4))
      line((12, 4.6), (12, 7.2))
      line((4.9, 8.5), (6.7, 10.3))
      line((19.1, 8.5), (17.3, 10.3))
    case .person:
      circle(12, 8.5, 3.6)
      p.move(to: pt(5, 19.5))
      p.addCurve(to: pt(19, 19.5), control1: pt(6, 13), control2: pt(18, 13))
    case .question:
      circle(12, 12, 8.5)
      p.move(to: pt(9.6, 9.9))
      p.addCurve(to: pt(12, 13.4), control1: pt(9.8, 6.4), control2: pt(16.8, 8.2))
      line((12, 16.3), (12, 16.4))
    case .diff:
      line((12, 4.5), (12, 13.5))
      line((7.5, 9), (16.5, 9))
      line((7.5, 18.5), (16.5, 18.5))
    case .file:
      p.move(to: pt(13.5, 4))
      p.addLine(to: pt(7.5, 4))
      p.addQuadCurve(to: pt(5.5, 6), control: pt(5.5, 4))
      p.addLine(to: pt(5.5, 18))
      p.addQuadCurve(to: pt(7.5, 20), control: pt(5.5, 20))
      p.addLine(to: pt(16.5, 20))
      p.addQuadCurve(to: pt(18.5, 18), control: pt(18.5, 20))
      p.addLine(to: pt(18.5, 9))
      p.closeSubpath()
      p.move(to: pt(13.5, 4))
      p.addLine(to: pt(13.5, 7.5))
      p.addQuadCurve(to: pt(15, 9), control: pt(13.5, 9))
      p.addLine(to: pt(18.5, 9))
    case .branch:
      circle(7, 6, 2.2)
      circle(7, 18, 2.2)
      circle(17, 8, 2.2)
      line((7, 8.2), (7, 15.8))
      p.move(to: pt(17, 10.2))
      p.addQuadCurve(to: pt(12, 14.2), control: pt(17, 14.2))
      p.addQuadCurve(to: pt(7, 15.8), control: pt(7, 14.2))
    case .copy:
      box(8, 4, 12, 12, 3)
      p.move(to: pt(4, 8.5))
      p.addLine(to: pt(4, 17))
      p.addQuadCurve(to: pt(7, 20), control: pt(4, 20))
      p.addLine(to: pt(15.5, 20))
    case .link:
      p.move(to: pt(13, 5))
      p.addLine(to: pt(19, 5))
      p.addLine(to: pt(19, 11))
      line((19, 5), (10.5, 13.5))
      p.move(to: pt(10, 6))
      p.addLine(to: pt(7, 6))
      p.addQuadCurve(to: pt(5, 8), control: pt(5, 6))
      p.addLine(to: pt(5, 17))
      p.addQuadCurve(to: pt(7, 19), control: pt(5, 19))
      p.addLine(to: pt(16, 19))
      p.addQuadCurve(to: pt(18, 17), control: pt(18, 19))
      p.addLine(to: pt(18, 14))
    case .more:
      for x: CGFloat in [6, 12, 18] { circle(x, 12, 0.8) }
    case .check:
      p.move(to: pt(5.5, 12.5))
      p.addLine(to: pt(9.7, 16.8))
      p.addLine(to: pt(18.5, 7.2))
    case .chevronRight:
      p.move(to: pt(9.5, 6.5))
      p.addLine(to: pt(15, 12))
      p.addLine(to: pt(9.5, 17.5))
    case .chevronLeft:
      p.move(to: pt(14.5, 6.5))
      p.addLine(to: pt(9, 12))
      p.addLine(to: pt(14.5, 17.5))
    case .reload:
      p.addArc(
        center: pt(12, 12), radius: 7.5 * unit, startAngle: .degrees(-31), endAngle: .degrees(-340),
        clockwise: true)
      p.move(to: pt(18.6, 4))
      p.addLine(to: pt(18.6, 8))
      p.addLine(to: pt(14.6, 8))
    case .stop:
      box(6.5, 6.5, 11, 11, 2.5)
    case .sidebar:
      box(3.5, 5, 17, 14, 3.5)
      line((9.5, 5), (9.5, 19))
    case .split:
      box(3.5, 5, 17, 14, 3.5)
      line((12, 5), (12, 19))
    case .laptop:
      box(4.5, 5, 15, 10.5, 2.2)
      line((2.5, 19), (21.5, 19))
    case .layers:
      p.move(to: pt(12, 4))
      p.addLine(to: pt(20.5, 8))
      p.addLine(to: pt(12, 12))
      p.addLine(to: pt(3.5, 8))
      p.closeSubpath()
      for y: CGFloat in [12, 16] {
        p.move(to: pt(3.5, y))
        p.addLine(to: pt(12, y + 4))
        p.addLine(to: pt(20.5, y))
      }
    }
    return p
  }
}
