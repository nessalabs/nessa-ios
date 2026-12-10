import SwiftUI

/// A reusable visual stage card for multi-step connection flows (Mac pairing,
/// organization sign-in). Shows an optional step progress bar, a lit icon badge
/// with ambient rim motion when in progress, clear title/detail copy, and an
/// action slot.
public struct NessaConnectionStageCard<Actions: View>: View {
  public enum Tone: Sendable {
    case active
    case success
    case neutral
  }

  private let icon: String
  private let title: String
  private let detail: String?
  private let tone: Tone
  private let step: (current: Int, total: Int)?
  private let actions: Actions
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  public init(
    icon: String,
    title: String,
    detail: String? = nil,
    tone: Tone = .active,
    step: (current: Int, total: Int)? = nil,
    @ViewBuilder actions: () -> Actions
  ) {
    self.icon = icon
    self.title = title
    self.detail = detail
    self.tone = tone
    self.step = step
    self.actions = actions()
  }

  public var body: some View {
    VStack(spacing: NessaSpacing.lg) {
      if let step, step.total > 1 {
        stepIndicator(current: step.current, total: step.total)
      }

      ZStack {
        Circle()
          .fill(badgeFill)
          .frame(width: PairingStyle.stageBadgeSize, height: PairingStyle.stageBadgeSize)
          .overlay(Circle().strokeBorder(badgeRim, lineWidth: PairingStyle.windowRim))
          .nessaRim(active: tone == .active, in: Circle())
        Image(systemName: icon)
          .font(tone == .success ? PairingStyle.stageSuccessIconFont : PairingStyle.stageIconFont)
          .foregroundStyle(iconColor)
          .contentTransition(.symbolEffect(.replace))
      }
      .accessibilityHidden(true)

      VStack(spacing: NessaSpacing.xs) {
        Text(title)
          .font(MessagesStyle.title)
          .foregroundStyle(MessagesStyle.foreground)
          .nessaShimmer(active: tone == .active)
          .multilineTextAlignment(.center)
        if let detail {
          Text(detail)
            .font(MessagesStyle.body)
            .foregroundStyle(MessagesStyle.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
      }

      actions
    }
    .padding(PairingStyle.stageCardPadding)
    .frame(maxWidth: .infinity, minHeight: PairingStyle.stageMinHeight)
    .nessaCard()
    .animation(reduceMotion ? nil : PairingStyle.stepAnimation, value: title)
  }

  private func stepIndicator(current: Int, total: Int) -> some View {
    HStack(spacing: PairingStyle.stepDotSpacing) {
      ForEach(0..<total, id: \.self) { index in
        let isCurrent = index == current
        let isCompleted = index < current
        Capsule()
          .fill(
            isCurrent || isCompleted
              ? NessaColor.accentInk
              : NessaColor.mutedForeground.opacity(0.35)
          )
          .frame(
            width: isCurrent
              ? PairingStyle.stepDotActiveWidth
              : PairingStyle.stepDotInactiveWidth,
            height: PairingStyle.stepDotHeight
          )
      }
    }
    .animation(reduceMotion ? nil : NessaMotion.morph, value: current)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Step \(current + 1) of \(total)")
  }

  private var badgeFill: Color {
    switch tone {
    case .active, .neutral: return MessagesStyle.control
    case .success: return NessaColor.accent.opacity(0.18)
    }
  }

  private var badgeRim: Color {
    switch tone {
    case .active, .neutral: return NessaColor.hairline
    case .success: return NessaColor.accentInk.opacity(0.45)
    }
  }

  private var iconColor: Color {
    switch tone {
    case .active, .neutral: return NessaColor.foreground
    case .success: return NessaColor.accentInk
    }
  }
}
