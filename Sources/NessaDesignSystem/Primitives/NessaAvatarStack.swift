import SwiftUI

/// Overlapping stack of up to 3 ``NessaAgentAvatar``s at `nessaMetrics.stackedAvatarSize`,
/// followed by a `"+N"` overflow pill when more agents are present.
public struct NessaAvatarStack: View {
  public struct Item: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let agent: String?
    public let progress: NessaProgressRing.Mode?
    public let badge: NessaAgentAvatar.Badge?

    public init(
      id: String,
      agent: String?,
      progress: NessaProgressRing.Mode? = nil,
      badge: NessaAgentAvatar.Badge? = nil
    ) {
      self.id = id
      self.agent = agent
      self.progress = progress
      self.badge = badge
    }
  }

  @Environment(\.nessaMetrics) private var metrics

  private let items: [Item]
  private let maxVisible: Int
  private let accessibilityLabelOverride: String?
  private let action: (() -> Void)?

  public init(
    items: [Item],
    maxVisible: Int = 3,
    accessibilityLabel: String? = nil,
    action: (() -> Void)? = nil
  ) {
    self.items = items
    self.maxVisible = max(maxVisible, 1)
    self.accessibilityLabelOverride = accessibilityLabel
    self.action = action
  }

  public var body: some View {
    if !items.isEmpty {
      if let action {
        Button(action: action) {
          stackContent
            .frame(minWidth: metrics.minTapTarget, minHeight: metrics.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.nessaPress)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(resolvedAccessibilityLabel)
        .accessibilityAddTraits(.isButton)
      } else {
        stackContent
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(resolvedAccessibilityLabel)
      }
    }
  }

  private var stackContent: some View {
    let visible = Array(items.prefix(maxVisible))
    let overflow = max(items.count - visible.count, 0)
    let avatarSize = metrics.stackedAvatarSize
    let overlap = (avatarSize * 0.28).rounded()

    return HStack(spacing: NessaSpacing.xs) {
      HStack(spacing: -overlap) {
        ForEach(Array(visible.enumerated()), id: \.element.id) { index, item in
          NessaAgentAvatar(
            agent: item.agent,
            size: avatarSize,
            progress: item.progress,
            badge: item.badge
          )
          .background {
            Circle()
              .stroke(NessaColor.ground, lineWidth: 2)
              .frame(width: avatarSize + 2, height: avatarSize + 2)
          }
          .zIndex(Double(visible.count - index))
        }
      }

      if overflow > 0 {
        Text("+\(overflow)")
          .nessaFont(.count)
          .monospacedDigit()
          .foregroundStyle(NessaColor.quietInk)
          .padding(.horizontal, NessaSpacing.xs)
          .frame(minHeight: avatarSize)
          .background(NessaColor.control, in: Capsule())
      }
    }
  }

  private var resolvedAccessibilityLabel: String {
    if let accessibilityLabelOverride {
      return accessibilityLabelOverride
    }
    if items.count == 1 {
      return "1 agent"
    }
    return "\(items.count) agents"
  }
}

// MARK: - Previews

private struct NessaAvatarStackPreview: View {
  private let sampleAgents = ["claude", "codex", "antigravity", "kiro", "opencode"]

  private func makeItems(count: Int) -> [NessaAvatarStack.Item] {
    (0..<count).map { index in
      NessaAvatarStack.Item(
        id: "agent-\(index)",
        agent: sampleAgents[index % sampleAgents.count],
        progress: index == 0 ? .steps(done: 2, total: 4) : nil
      )
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.md) {
      NessaAvatarStack(items: makeItems(count: 1)) {}
      NessaAvatarStack(items: makeItems(count: 3)) {}
      NessaAvatarStack(items: makeItems(count: 16), accessibilityLabel: "Show 16 active agents") {}
      NessaAvatarStack(items: []) {}
    }
    .padding(NessaSpacing.lg)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(NessaColor.ground)
  }
}

#Preview("AvatarStack — Dark") {
  NessaAvatarStackPreview()
    .preferredColorScheme(.dark)
}

#Preview("AvatarStack — Light") {
  NessaAvatarStackPreview()
    .preferredColorScheme(.light)
}

#Preview("AvatarStack — Accessibility XXL") {
  NessaAvatarStackPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}
