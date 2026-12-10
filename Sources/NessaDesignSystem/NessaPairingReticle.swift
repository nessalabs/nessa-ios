import SwiftUI

/// The viewfinder overlay drawn over the live camera while scanning a desktop orb.
/// Shows a subtle circular target ring and corner alignment ticks; pulses into the
/// accent tint when an orb is spotted so the user knows to hold steady.
public struct NessaPairingReticle: View {
  private let scanning: Bool
  private let spotted: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  public init(scanning: Bool, spotted: Bool) {
    self.scanning = scanning
    self.spotted = spotted
  }

  public var body: some View {
    let shape = RoundedRectangle(cornerRadius: PairingStyle.windowRadius, style: .continuous)
    ZStack {
      if scanning {
        // Gentle edge vignette keeps focus on the centered orb ring.
        RadialGradient(
          stops: [
            .init(color: .clear, location: 0.42),
            .init(color: Color.black.opacity(PairingStyle.reticleScrimOpacity), location: 1),
          ],
          center: .center,
          startRadius: PairingStyle.reticleDiameter * 0.35,
          endRadius: PairingStyle.window * 0.72
        )
        .clipShape(shape)

        cornerGuides
          .padding(PairingStyle.reticleCornerInset)

        Circle()
          .strokeBorder(
            spotted ? NessaColor.accentInk : NessaColor.foreground.opacity(PairingStyle.reticleIdleOpacity),
            style: StrokeStyle(
              lineWidth: spotted ? PairingStyle.reticleSpottedStroke : PairingStyle.reticleStroke,
              dash: spotted ? [] : [5, 7]
            )
          )
          .frame(width: PairingStyle.reticleDiameter, height: PairingStyle.reticleDiameter)
          .scaleEffect(spotted ? PairingStyle.reticleSpottedScale : 1)
          .shadow(
            color: spotted ? NessaColor.accent.opacity(0.55) : .clear,
            radius: spotted ? 14 : 0
          )
          .animation(reduceMotion ? nil : NessaMotion.morph, value: spotted)
      }
    }
    .frame(width: PairingStyle.window, height: PairingStyle.window)
    .nessaRim(active: scanning, in: shape)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private var cornerGuides: some View {
    let color = spotted
      ? NessaColor.accentInk.opacity(PairingStyle.reticleSpottedOpacity)
      : NessaColor.foreground.opacity(PairingStyle.reticleIdleOpacity)
    return ReticleCorners(
      length: PairingStyle.reticleCornerLength,
      radius: PairingStyle.reticleCornerRadius
    )
    .stroke(color, style: StrokeStyle(lineWidth: PairingStyle.reticleStroke, lineCap: .round))
    .animation(reduceMotion ? nil : NessaMotion.standard(), value: spotted)
  }
}

private struct ReticleCorners: Shape {
  let length: CGFloat
  let radius: CGFloat

  func path(in rect: CGRect) -> Path {
    var path = Path()
    let r = min(radius, length / 2)

    // Top-left
    path.move(to: CGPoint(x: rect.minX, y: rect.minY + length))
    path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
    path.addQuadCurve(
      to: CGPoint(x: rect.minX + r, y: rect.minY),
      control: CGPoint(x: rect.minX, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.minX + length, y: rect.minY))

    // Top-right
    path.move(to: CGPoint(x: rect.maxX - length, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
    path.addQuadCurve(
      to: CGPoint(x: rect.maxX, y: rect.minY + r),
      control: CGPoint(x: rect.maxX, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + length))

    // Bottom-right
    path.move(to: CGPoint(x: rect.maxX, y: rect.maxY - length))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
    path.addQuadCurve(
      to: CGPoint(x: rect.maxX - r, y: rect.maxY),
      control: CGPoint(x: rect.maxX, y: rect.maxY))
    path.addLine(to: CGPoint(x: rect.maxX - length, y: rect.maxY))

    // Bottom-left
    path.move(to: CGPoint(x: rect.minX + length, y: rect.maxY))
    path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
    path.addQuadCurve(
      to: CGPoint(x: rect.minX, y: rect.maxY - r),
      control: CGPoint(x: rect.minX, y: rect.maxY))
    path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - length))

    return path
  }
}
