import SwiftUI

/// An agent's logo on its own colour, as the desktop shows it; an agent without one here shows
/// its first letter. `agent` is the gateway's name for it ("claude"); its spoken name stays with
/// the text beside it.
public struct NessaAgentTile: View {
  private let agent: String?
  private let size: CGFloat
  public init(agent: String?, size: CGFloat = NessaAgentTileStyle.row) {
    self.agent = agent
    self.size = size
  }

  public var body: some View {
    let art = NessaAgentArt.of(agent)
    RoundedRectangle(cornerRadius: size * NessaAgentTileStyle.corner, style: .continuous)
      .fill(LinearGradient(colors: art.ground, startPoint: .top, endPoint: .bottom))
      .overlay {
        if let mark = art.mark {
          NessaAgentMark(path: mark)
            .fill(art.ink, style: FillStyle(eoFill: true))
            .frame(width: size * art.scale, height: size * art.scale)
        } else if let letter = agent?.first {
          Text(letter.uppercased())
            .font(.system(size: size * NessaAgentTileStyle.letter, weight: .semibold))
            .foregroundStyle(art.ink)
        } else {
          // Not known yet, as in the lists.
          NessaIcon(.agents, size: size * NessaAgentTileStyle.unknown).foregroundStyle(art.ink)
        }
      }
      .frame(width: size, height: size)
      .accessibilityHidden(true)
  }
}

extension NessaAgentTile {
  /// The tile inside a line of words, before those it belongs to.
  public static func inline(agent: String?, size: CGFloat) -> Text {
    guard
      let tile = NessaPicture.of([agent ?? "", "\(size)"], content: { Self(agent: agent, size: size) })
    else { return Text(verbatim: "") }
    // Words stand on their line; the tile sits around their middle. The space never breaks.
    return Text(tile).baselineOffset(-size * NessaAgentTileStyle.drop)
      .accessibilityLabel(Text(verbatim: "Chat")) + Text(verbatim: "\u{202F}")
  }
}

public enum NessaAgentTileStyle {
  /// In a list, and beside the two lines of a chat's title.
  public static let row: CGFloat = 28
  public static let title: CGFloat = 32
  /// Inside a line of a chat's words.
  public static let inline: CGFloat = 15
  public static let inlineCaption: CGFloat = 12
  static let drop: CGFloat = 0.14
  static let corner: CGFloat = 0.28
  static let letter: CGFloat = 0.46
  static let unknown: CGFloat = 0.62
}

/// What one agent's tile is drawn from. Each path is read once.
struct NessaAgentArt {
  let ground: [Color]
  var ink = Color.white
  var mark: Path?
  /// The 24-point grid's side as a part of the tile's.
  var scale: CGFloat = 30 / 44

  private static let gray = [Color(hex: 0x5B5B63), Color(hex: 0x3B3B42)]
  private static let known: [String: NessaAgentArt] = [
    "claude": NessaAgentArt(
      ground: [Color(hex: 0xE38B6E), Color(hex: 0xCB6846)], mark: path(NessaAgentMarks.claude)),
    "codex": NessaAgentArt(
      ground: [Color(hex: 0x9D97FF), Color(hex: 0x6F8DFF), Color(hex: 0x3F49F5)],
      mark: path(NessaAgentMarks.codex), scale: 31 / 44 * 24 / 18),
    "opencode": NessaAgentArt(ground: gray, mark: path(NessaAgentMarks.opencode)),
    "kiro": NessaAgentArt(
      ground: [Color(hex: 0xA868FF), Color(hex: 0x7F35EE)], mark: path(NessaAgentMarks.kiro)),
    "antigravity": NessaAgentArt(
      ground: [.white, Color(hex: 0xE9EAEE)], ink: Color(hex: 0x3B3B42),
      mark: path(NessaAgentMarks.antigravity)),
  ]
  static func of(_ agent: String?) -> NessaAgentArt {
    agent.flatMap { known[$0] } ?? NessaAgentArt(ground: gray)
  }

  /// Reads a path of `NessaAgentMarks`: M, L and C with absolute numbers, and Z.
  static func path(_ text: String) -> Path {
    var path = Path()
    var words = text.split(whereSeparator: \.isWhitespace).makeIterator()
    func point() -> CGPoint {
      let x = words.next().flatMap { Double($0) } ?? 0
      let y = words.next().flatMap { Double($0) } ?? 0
      return CGPoint(x: x, y: y)
    }
    while let command = words.next() {
      switch command {
      case "M": path.move(to: point())
      case "L": path.addLine(to: point())
      case "C":
        let first = point()
        let second = point()
        path.addCurve(to: point(), control1: first, control2: second)
      default: path.closeSubpath()
      }
    }
    return path
  }
}

private struct NessaAgentMark: Shape {
  let path: Path
  func path(in rect: CGRect) -> Path {
    path.applying(
      CGAffineTransform(translationX: rect.minX, y: rect.minY)
        .scaledBy(x: rect.width / 24, y: rect.height / 24))
  }
}
