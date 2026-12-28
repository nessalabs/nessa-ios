import SwiftUI

/// What a file is, drawn as a small colored sheet with a turned corner, as the desktop draws it
/// (`src/desktop/ui/file-glyph`).
public struct NessaFileGlyph: View {
  public enum Kind: String, CaseIterable, Sendable {
    case document, page, dashboard, text, word, spreadsheet, slides, pdf, image, video, audio
    case code, data, archive, other
  }
  private let kind: Kind
  private let size: CGFloat
  public init(_ kind: Kind, size: CGFloat) {
    self.kind = kind
    self.size = size
  }

  public var body: some View {
    let art = NessaFileArt.all[kind]!
    Canvas { context, area in
      context.scaleBy(x: area.width / 20, y: area.height / 20)
      context.fill(
        NessaFileArt.sheet,
        with: .linearGradient(
          Gradient(colors: art.ground), startPoint: CGPoint(x: 0, y: 1.5),
          endPoint: CGPoint(x: 0, y: 18.5)))
      context.fill(NessaFileArt.corner, with: .color(art.fold))
      context.translateBy(x: 10, y: 10.5)
      context.scaleBy(x: 0.88, y: 0.88)
      context.translateBy(x: -10, y: -12.35)
      for (path, width) in art.ink {
        if width == 0 {
          context.fill(path, with: .color(.white), style: FillStyle(eoFill: true))
        } else {
          context.stroke(
            path, with: .color(.white),
            style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
      }
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

/// One kind's colors and marks, on a 20-point grid. A mark's number is its line's width, 0 for
/// one that is filled. Each path is read once.
private struct NessaFileArt {
  let ground: [Color]
  let fold: Color
  let ink: [(Path, CGFloat)]
  private init(_ top: UInt, _ bottom: UInt, fold: UInt, ink: [(String, CGFloat)]) {
    ground = [Color(hex: top), Color(hex: bottom)]
    self.fold = Color(hex: fold)
    self.ink = ink.map { (NessaAgentArt.path($0.0), $0.1) }
  }

  static let all = Dictionary(
    uniqueKeysWithValues: NessaFileGlyph.Kind.allCases.map { ($0, of($0)) })
  static let sheet = NessaAgentArt.path(
    """
    M 5.1 1.5 L 12.5 1.5 C 13.1 1.5 13.6 1.7 14 2.1 L 16.9 5 C 17.3 5.4 17.5 5.9 17.5 6.5 L 17.5 \
    15.9 C 17.5 17.336 16.336 18.5 14.9 18.5 L 5.1 18.5 C 3.664 18.5 2.5 17.336 2.5 15.9 L 2.5 \
    4.1 C 2.5 2.664 3.664 1.5 5.1 1.5 Z
    """)
  static let corner = NessaAgentArt.path(
    """
    M 12.8 1.52 C 13.233 1.587 13.6 1.78 13.9 2.1 L 16.8 5 C 17.133 5.333 17.327 5.733 17.38 6.2 \
    L 14.8 6.2 C 14.323 6.2 13.865 6.01 13.527 5.673 C 13.19 5.335 13 4.877 13 4.4 Z
    """)

  private static func of(_ kind: NessaFileGlyph.Kind) -> NessaFileArt {
    switch kind {
    case .document:
      NessaFileArt(
        0x5BA0FA, 0x397DD4, fold: 0xB1D4FF,
        ink: [
          (
            """
            M 6.9 9.6 L 13.1 9.6 M 6.9 12.3 L 13.1 12.3 M 6.9 15 L 10.3 15
            """, 1.4
          )
        ])
    case .page:
      NessaFileArt(
        0xA18BF3, 0x8169CE, fold: 0xD1C9FF,
        ink: [
          (
            """
            M 7.7 9 L 12.3 9 C 13.128 9 13.8 9.672 13.8 10.5 L 13.8 13.9 C 13.8 14.728 13.128 \
            15.4 12.3 15.4 L 7.7 15.4 C 6.872 15.4 6.2 14.728 6.2 13.9 L 6.2 10.5 C 6.2 9.672 \
            6.872 9 7.7 9 Z
            """, 1.3
          ),
          (
            """
            M 6.4 11.2 L 13.6 11.2
            """, 1.3
          )
        ])
    case .dashboard:
      NessaFileArt(
        0xE29936, 0xBE7700, fold: 0xFDD7AC,
        ink: [
          (
            """
            M 7.2 15.2 L 7.2 12.8 M 10 15.2 L 10 9.4 M 12.8 15.2 L 12.8 11.2
            """, 1.8
          )
        ])
    case .text:
      NessaFileArt(
        0x979FAB, 0x767E8A, fold: 0xCDD1D8,
        ink: [
          (
            """
            M 7.2 9.5 L 12.8 9.5 M 10 9.5 L 10 15.2
            """, 1.6
          )
        ])
    case .word:
      NessaFileArt(
        0x629BFF, 0x4278E1, fold: 0xB3D2FF,
        ink: [
          (
            """
            M 6.4 9.8 L 8.1 15 L 10 10.9 L 11.9 15 L 13.6 9.8
            """, 1.5
          )
        ])
    case .spreadsheet:
      NessaFileArt(
        0x58B575, 0x329355, fold: 0xB2DEBC,
        ink: [
          (
            """
            M 6.9 9 L 9.3 9 L 9.3 11.6 L 6.3 11.6 L 6.3 9.6 C 6.3 9.27 6.57 9 6.9 9 Z M 10.7 9 L \
            13.1 9 C 13.43 9 13.7 9.27 13.7 9.6 L 13.7 11.6 L 10.7 11.6 Z M 6.3 12.9 L 9.3 12.9 \
            L 9.3 15.5 L 6.9 15.5 C 6.569 15.5 6.3 15.231 6.3 14.9 Z M 10.7 12.9 L 13.7 12.9 L \
            13.7 14.9 C 13.7 15.231 13.431 15.5 13.1 15.5 L 10.7 15.5 Z
            """, 0
          )
        ])
    case .slides:
      NessaFileArt(
        0xEC7B38, 0xC65802, fold: 0xFEC2A4,
        ink: [
          (
            """
            M 6.9 8.7 L 13.1 8.7 C 13.5 8.7 13.8 9 13.8 9.4 L 13.8 12.8 C 13.8 13.2 13.5 13.5 \
            13.1 13.5 L 6.9 13.5 C 6.513 13.5 6.2 13.187 6.2 12.8 L 6.2 9.4 C 6.2 9 6.5 8.7 6.9 \
            8.7 Z
            """, 0
          ),
          (
            """
            M 8.4 15.35 L 11.6 15.35
            """, 1.3
          )
        ])
    case .pdf:
      NessaFileArt(
        0xFF645F, 0xD73E3F, fold: 0xFFB9B2,
        ink: [
          (
            """
            M 7.9 15.4 L 7.9 9.4 L 10.4 9.4 C 11.449 9.4 12.3 10.251 12.3 11.3 C 12.3 12.349 \
            11.449 13.2 10.4 13.2 L 7.9 13.2
            """, 1.6
          )
        ])
    case .image:
      NessaFileArt(
        0xE670AC, 0xC04E8A, fold: 0xFABCD8,
        ink: [
          (
            """
            M 7.6 8.9 L 12.4 8.9 C 13.228 8.9 13.9 9.572 13.9 10.4 L 13.9 14.3 C 13.9 15.128 \
            13.228 15.8 12.4 15.8 L 7.6 15.8 C 6.772 15.8 6.1 15.128 6.1 14.3 L 6.1 10.4 C 6.1 \
            9.572 6.772 8.9 7.6 8.9 Z M 8.5 10.2 C 7.975 10.2 7.55 10.625 7.55 11.15 C 7.55 \
            11.675 7.975 12.1 8.5 12.1 C 9.025 12.1 9.45 11.675 9.45 11.15 C 9.45 10.625 9.025 \
            10.2 8.5 10.2 Z M 7.3 14.7 L 12.7 14.7 L 12.7 13.5 L 11.3 11.9 L 9.2 14.1 L 8.4 13.4 \
            L 7.3 14.3 Z
            """, 0
          )
        ])
    case .video:
      NessaFileArt(
        0xBA80EA, 0x985EC5, fold: 0xDFC3FA,
        ink: [
          (
            """
            M 7.25 9.75 C 7.25 9 8.05 8.55 8.7 8.93 L 13 11.53 C 13.62 11.9 13.62 12.8 13 13.17 \
            L 8.7 15.77 C 8.405 15.953 8.034 15.96 7.732 15.789 C 7.43 15.618 7.246 15.297 7.25 \
            14.95 Z
            """, 0
          )
        ])
    case .audio:
      NessaFileArt(
        0xF46A82, 0xCD4762, fold: 0xFFBAC2,
        ink: [
          (
            """
            M 6.7 11.75 L 6.7 12.95 M 8.35 10.55 L 8.35 14.15 M 10 9.45 L 10 15.25 M 11.65 10.55 \
            L 11.65 14.15 M 13.3 11.75 L 13.3 12.95
            """, 1.1
          )
        ])
    case .code:
      NessaFileArt(
        0x29AED4, 0x008CB0, fold: 0xA6DBED,
        ink: [
          (
            """
            M 8.3 10 L 6.3 12.3 L 8.3 14.6 M 11.7 10 L 13.7 12.3 L 11.7 14.6
            """, 1.5
          )
        ])
    case .data:
      NessaFileArt(
        0x31B4AB, 0x009289, fold: 0xA8DDD8,
        ink: [
          (
            """
            M 8.7 9.3 C 7.4 9.3 7.4 9.8 7.4 10.7 C 7.4 11.7 7.2 12.3 6.4 12.3 C 7.2 12.3 7.4 \
            12.9 7.4 13.9 C 7.4 14.8 7.4 15.3 8.7 15.3 M 11.3 9.3 C 12.6 9.3 12.6 9.8 12.6 10.7 \
            C 12.6 11.7 12.8 12.3 13.6 12.3 C 12.8 12.3 12.6 12.9 12.6 13.9 C 12.6 14.8 12.6 \
            15.3 11.3 15.3
            """, 1.25
          )
        ])
    case .archive:
      NessaFileArt(
        0xC09747, 0x9E7620, fold: 0xE3CEA9,
        ink: [
          (
            """
            M 6.8 8.9 L 13.2 8.9 C 13.6 8.9 13.9 9.2 13.9 9.6 L 13.9 10.5 C 13.9 10.9 13.6 11.2 \
            13.2 11.2 L 6.8 11.2 C 6.413 11.2 6.1 10.887 6.1 10.5 L 6.1 9.6 C 6.1 9.2 6.4 8.9 \
            6.8 8.9 Z M 6.7 12 L 13.3 12 L 13.3 14.5 C 13.3 15.25 12.75 15.8 12 15.8 L 8 15.8 C \
            7.25 15.8 6.7 15.25 6.7 14.5 Z M 9.2 12.9 C 8.924 12.9 8.7 13.124 8.7 13.4 C 8.7 \
            13.676 8.924 13.9 9.2 13.9 L 10.8 13.9 C 11.076 13.9 11.3 13.676 11.3 13.4 C 11.3 \
            13.124 11.076 12.9 10.8 12.9 Z
            """, 0
          )
        ])
    case .other:
      NessaFileArt(
        0x979FAB, 0x767E8A, fold: 0xCDD1D8,
        ink: [
          (
            """
            M 7.4 12.35 L 7.41 12.35 M 10 12.35 L 10.01 12.35 M 12.6 12.35 L 12.61 12.35
            """, 2
          )
        ])
    }
  }
}
