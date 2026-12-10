import SwiftUI

/// A compact live status dot with an optional label, used across Settings,
/// Connection, and the Sidebar so connection state reads consistently everywhere.
public struct NessaStatusBadge: View {
  public enum State: Equatable, Sendable {
    case connected
    case reconnecting
    case disconnected
    case error
  }

  private let state: State
  private let label: String?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase

  public init(state: State, label: String? = nil) {
    self.state = state
    self.label = label
  }

  public var body: some View {
    HStack(spacing: NessaSpacing.xs) {
      dot
      if let label {
        Text(label)
          .font(MessagesStyle.caption)
          .foregroundStyle(labelColor)
          .lineLimit(1)
          .truncationMode(.tail)
      }
    }
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder private var dot: some View {
    if state == .reconnecting && !reduceMotion {
      TimelineView(
        .animation(minimumInterval: 1.0 / 24, paused: scenePhase != .active)
      ) { context in
        let phase = context.date.timeIntervalSinceReferenceDate
          .truncatingRemainder(dividingBy: PairingStyle.statusPulsePeriod)
          / PairingStyle.statusPulsePeriod
        let wave = 0.5 - 0.5 * cos(phase * 2 * .pi)
        let opacity = PairingStyle.statusPulseMinOpacity
          + (1 - PairingStyle.statusPulseMinOpacity) * wave
        Circle()
          .fill(dotColor.opacity(opacity))
          .frame(width: MessagesStyle.statusDot, height: MessagesStyle.statusDot)
      }
    } else {
      Circle()
        .fill(dotColor)
        .frame(width: MessagesStyle.statusDot, height: MessagesStyle.statusDot)
    }
  }

  private var dotColor: Color {
    switch state {
    case .connected: return NessaColor.accent
    case .reconnecting: return NessaColor.accentInk
    case .disconnected: return NessaColor.mutedForeground
    case .error: return NessaColor.destructive
    }
  }

  private var labelColor: Color {
    switch state {
    case .error: return MessagesStyle.danger
    case .connected, .reconnecting, .disconnected: return MessagesStyle.secondary
    }
  }
}
