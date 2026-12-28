import SwiftUI

/// A chat's face: a smooth, subtle dark gradient disc tinted from the seed's
/// hue so every chat has a distinct, calm identity.
/// The same seed draws the same disc on every launch and device.
public struct NessaAvatarDisc: View {
  private let paint: NessaAvatarPaint
  private let size: CGFloat

  public init(seed: String, size: CGFloat) {
    self.paint = NessaAvatarPaint(seed: seed)
    self.size = size
  }

  public var body: some View {
    ZStack {
      Circle()
        .fill(
          LinearGradient(
            colors: [paint.topColor, paint.bottomColor],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
          )
        )
      Circle()
        .fill(
          RadialGradient(
            colors: [paint.glowColor, .clear],
            center: paint.highlightCenter,
            startRadius: 0,
            endRadius: size * 0.72
          )
        )
    }
    .frame(width: size, height: size)
    .clipShape(Circle())
    .overlay(Circle().strokeBorder(NessaColor.hairline, lineWidth: 0.75))
    .accessibilityHidden(true)
  }
}

/// Deterministic palette derived from a chat seed. Separate from the view so
/// the color choice is plain value data.
struct NessaAvatarPaint {
  let hue: Double
  let highlightCenter: UnitPoint

  init(seed: String) {
    var random = SeededRandom(seed: seed)
    let index = Int(random.nextBits() % UInt64(NessaColor.agentHues.count))
    let baseHue = NessaColor.agentHues[index]
    let drift = random.next(in: -14...14)
    self.hue = ((baseHue + drift).truncatingRemainder(dividingBy: 360) + 360)
      .truncatingRemainder(dividingBy: 360) / 360
    self.highlightCenter = UnitPoint(
      x: random.next(in: 0.25...0.75),
      y: random.next(in: 0.2...0.55)
    )
  }

  var topColor: Color {
    Color(hue: hue, saturation: 0.34, brightness: 0.34)
  }

  var bottomColor: Color {
    Color(hue: hue, saturation: 0.28, brightness: 0.16)
  }

  var glowColor: Color {
    Color(hue: hue, saturation: 0.42, brightness: 0.72, opacity: 0.45)
  }
}

/// SplitMix64 over a stable FNV-1a hash: `String.hashValue` changes on every launch.
struct SeededRandom {
  private var state: UInt64
  init(seed: String) {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in seed.utf8 {
      hash ^= UInt64(byte)
      hash = hash &* 0x0000_0100_0000_01B3
    }
    state = hash
  }
  mutating func nextBits() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
  mutating func next(in range: ClosedRange<Double>) -> Double {
    let unit = Double(nextBits() >> 11) / Double(1 << 53)
    return range.lowerBound + unit * (range.upperBound - range.lowerBound)
  }
}
