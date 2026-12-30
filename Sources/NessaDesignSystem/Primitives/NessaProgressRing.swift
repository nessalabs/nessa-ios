import SwiftUI

/// Circular progress ring designed to frame an avatar.
///
/// Supports either determinate progress (`done / total` steps) or an indeterminate
/// short moving arc. Stands still when Reduce Motion is enabled.
public struct NessaProgressRing: View {
  public enum Mode: Sendable, Equatable, Hashable {
    case determinate(Double)
    case indeterminate

    /// Builds a determinate mode from completed and total steps, falling back to
    /// `.indeterminate` when `total` is not positive.
    public static func steps(done: Int, total: Int) -> Mode {
      guard total > 0 else { return .indeterminate }
      let ratio = Double(done) / Double(total)
      return .determinate(min(max(ratio, 0), 1))
    }
  }

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isSpinning = false

  private let mode: Mode
  private let lineWidth: CGFloat
  private let trackColor: Color
  private let progressColor: Color

  public init(
    mode: Mode,
    lineWidth: CGFloat = 2.5,
    trackColor: Color = NessaColor.hairline,
    progressColor: Color = NessaColor.ink
  ) {
    self.mode = mode
    self.lineWidth = lineWidth
    self.trackColor = trackColor
    self.progressColor = progressColor
  }

  public var body: some View {
    ZStack {
      Circle()
        .stroke(trackColor, lineWidth: lineWidth)

      switch mode {
      case .determinate(let value):
        let clamped = min(max(value, 0), 1)
        Circle()
          .trim(from: 0, to: clamped)
          .stroke(
            progressColor,
            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
          )
          .rotationEffect(.degrees(-90))
          .animation(reduceMotion ? nil : NessaMotion.standard(), value: clamped)

      case .indeterminate:
        Circle()
          .trim(from: 0, to: 0.28)
          .stroke(
            progressColor,
            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
          )
          .rotationEffect(.degrees(isSpinning && !reduceMotion ? 270 : -90))
          .id(reduceMotion)
          .onAppear { updateSpinning() }
          .onChange(of: reduceMotion) { _, _ in updateSpinning() }
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Progress")
    .accessibilityValue(accessibilityValueText)
  }

  private func updateSpinning() {
    guard mode == .indeterminate, !reduceMotion else {
      isSpinning = false
      return
    }
    isSpinning = false
    withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) {
      isSpinning = true
    }
  }

  private var accessibilityValueText: String {
    switch mode {
    case .determinate(let value):
      let percent = Int((min(max(value, 0), 1) * 100).rounded())
      return "\(percent)%"
    case .indeterminate:
      return "In progress"
    }
  }
}

// MARK: - Previews

private struct NessaProgressRingPreview: View {
  var body: some View {
    HStack(spacing: NessaSpacing.lg) {
      NessaProgressRing(mode: .steps(done: 0, total: 4))
        .frame(width: 40, height: 40)
      NessaProgressRing(mode: .steps(done: 1, total: 4))
        .frame(width: 40, height: 40)
      NessaProgressRing(mode: .steps(done: 3, total: 4))
        .frame(width: 40, height: 40)
      NessaProgressRing(mode: .steps(done: 4, total: 4))
        .frame(width: 40, height: 40)
      NessaProgressRing(mode: .indeterminate)
        .frame(width: 40, height: 40)
    }
    .padding(NessaSpacing.lg)
    .background(NessaColor.ground)
  }
}

#Preview("ProgressRing — Dark") {
  NessaProgressRingPreview()
    .preferredColorScheme(.dark)
}

#Preview("ProgressRing — Light") {
  NessaProgressRingPreview()
    .preferredColorScheme(.light)
}

#Preview("ProgressRing — Accessibility XXL") {
  NessaProgressRingPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}
