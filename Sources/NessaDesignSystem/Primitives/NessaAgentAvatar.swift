import SwiftUI

/// Circular agent avatar showing the agent's mark (or a neutral mark when unknown),
/// an optional ``NessaProgressRing``, and an optional status badge (`.asks` or `.done`).
public struct NessaAgentAvatar: View {
  public enum Badge: Sendable, Equatable, Hashable {
    /// Waiting on the person's answer (question mark glyph).
    case asks
    /// Completed work (check glyph).
    case done

    var accessibilityDescription: String {
      switch self {
      case .asks: "Needs your answer"
      case .done: "Finished"
      }
    }
  }

  @Environment(\.nessaMetrics) private var metrics

  private let agent: String?
  private let size: CGFloat?
  private let progress: NessaProgressRing.Mode?
  private let badge: Badge?

  public init(
    agent: String?,
    size: CGFloat? = nil,
    progress: NessaProgressRing.Mode? = nil,
    badge: Badge? = nil
  ) {
    self.agent = agent
    self.size = size
    self.progress = progress
    self.badge = badge
  }

  public var body: some View {
    let diameter = size ?? metrics.avatarSize
    let ringLineWidth: CGFloat = diameter >= 34 ? 2.5 : 2
    let ringInset: CGFloat = progress == nil ? 0 : ringLineWidth + 2
    let discSize = max(diameter - ringInset * 2, 12)

    ZStack {
      avatarDisc(size: discSize)

      if let progress {
        NessaProgressRing(mode: progress, lineWidth: ringLineWidth)
          .frame(width: diameter, height: diameter)
      }
    }
    .frame(width: diameter, height: diameter)
    .overlay(alignment: .bottomTrailing) {
      if let badge {
        badgeView(badge, avatarDiameter: diameter)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityDescription)
  }

  @ViewBuilder
  private func avatarDisc(size discSize: CGFloat) -> some View {
    let normalized = agent?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let art = NessaAgentArt.of(normalized)

    if let mark = art.mark {
      Circle()
        .fill(LinearGradient(colors: art.ground, startPoint: .top, endPoint: .bottom))
        .overlay {
          AgentAvatarMarkShape(path: mark)
            .fill(art.ink, style: FillStyle(eoFill: true))
            .frame(width: discSize * art.scale, height: discSize * art.scale)
        }
        .frame(width: discSize, height: discSize)
    } else {
      Circle()
        .fill(NessaColor.control)
        .overlay {
          NessaIcon(.agents, size: discSize * 0.46, weight: 1.5)
            .foregroundStyle(NessaColor.quietInk)
        }
        .frame(width: discSize, height: discSize)
    }
  }

  @ViewBuilder
  private func badgeView(_ badge: Badge, avatarDiameter: CGFloat) -> some View {
    let badgeSize = max((avatarDiameter * 0.42).rounded(), 14)

    ZStack {
      Circle()
        .fill(NessaColor.ink)
        .overlay {
          Circle()
            .strokeBorder(NessaColor.ground, lineWidth: 1.5)
        }

      switch badge {
      case .asks:
        Text("?")
          .font(.system(size: badgeSize * 0.62, weight: .bold))
          .foregroundStyle(NessaColor.ground)
      case .done:
        NessaIcon(.check, size: badgeSize * 0.58, weight: 2.0)
          .foregroundStyle(NessaColor.ground)
      }
    }
    .frame(width: badgeSize, height: badgeSize)
    .offset(x: 2, y: 2)
  }

  private var accessibilityDescription: String {
    var parts: [String] = []
    if let trimmed = agent?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
      parts.append(trimmed.capitalized)
    } else {
      parts.append("Agent")
    }

    if let progress {
      switch progress {
      case .determinate(let value):
        let percent = Int((min(max(value, 0), 1) * 100).rounded())
        parts.append("\(percent)% complete")
      case .indeterminate:
        parts.append("Working")
      }
    }

    if let badge {
      parts.append(badge.accessibilityDescription)
    }

    return parts.joined(separator: ", ")
  }
}

private struct AgentAvatarMarkShape: Shape {
  let path: Path

  func path(in rect: CGRect) -> Path {
    path.applying(
      CGAffineTransform(translationX: rect.minX, y: rect.minY)
        .scaledBy(x: rect.width / 24, y: rect.height / 24)
    )
  }
}

// MARK: - Previews

private struct NessaAgentAvatarPreview: View {
  var body: some View {
    VStack(spacing: NessaSpacing.md) {
      HStack(spacing: NessaSpacing.md) {
        NessaAgentAvatar(agent: "claude")
        NessaAgentAvatar(agent: "codex")
        NessaAgentAvatar(agent: "opencode")
        NessaAgentAvatar(agent: "kiro")
        NessaAgentAvatar(agent: "antigravity")
        NessaAgentAvatar(agent: nil)
      }

      HStack(spacing: NessaSpacing.md) {
        NessaAgentAvatar(agent: "claude", progress: .steps(done: 3, total: 5))
        NessaAgentAvatar(agent: "codex", progress: .indeterminate)
        NessaAgentAvatar(agent: "antigravity", badge: .asks)
        NessaAgentAvatar(agent: "kiro", badge: .done)
        NessaAgentAvatar(agent: "unknown", progress: .steps(done: 2, total: 4), badge: .asks)
      }
    }
    .padding(NessaSpacing.lg)
    .background(NessaColor.ground)
  }
}

#Preview("AgentAvatar — Dark") {
  NessaAgentAvatarPreview()
    .preferredColorScheme(.dark)
}

#Preview("AgentAvatar — Light") {
  NessaAgentAvatarPreview()
    .preferredColorScheme(.light)
}

#Preview("AgentAvatar — Duo") {
  NessaAgentAvatarPreview()
    .environment(\.nessaMetrics, .duo)
    .preferredColorScheme(.dark)
}

#Preview("AgentAvatar — Accessibility XXL") {
  NessaAgentAvatarPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}
