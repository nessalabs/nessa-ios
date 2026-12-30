import SwiftUI

/// Toggle styled with `NessaColor.accent` tint and accessible labeling.
public struct NessaSwitch: View {
  @Environment(\.nessaMetrics) private var metrics

  private let title: String?
  private let detail: String?
  private let accessibilityLabelOverride: String?
  @Binding private var isOn: Bool

  public init(
    _ title: String,
    detail: String? = nil,
    isOn: Binding<Bool>
  ) {
    self.title = title
    self.detail = detail
    self.accessibilityLabelOverride = nil
    self._isOn = isOn
  }

  /// Label-hidden switch for compact rows that provide their own title layout.
  public init(
    isOn: Binding<Bool>,
    accessibilityLabel: String
  ) {
    self.title = nil
    self.detail = nil
    self.accessibilityLabelOverride = accessibilityLabel
    self._isOn = isOn
  }

  public var body: some View {
    if let title {
      Toggle(isOn: $isOn) {
        VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
          Text(title)
            .nessaFont(.text)
            .foregroundStyle(NessaColor.ink)

          if let detail, !detail.isEmpty {
            Text(detail)
              .nessaFont(.secondLine)
              .foregroundStyle(NessaColor.quietInk)
          }
        }
      }
      .toggleStyle(.switch)
      .tint(NessaColor.accent)
      .frame(minHeight: metrics.minTapTarget)
    } else {
      Toggle(isOn: $isOn) {
        EmptyView()
      }
      .labelsHidden()
      .toggleStyle(.switch)
      .tint(NessaColor.accent)
      .frame(minWidth: metrics.minTapTarget, minHeight: metrics.minTapTarget)
      .accessibilityLabel(accessibilityLabelOverride ?? "")
    }
  }
}

// MARK: - Previews

private struct NessaSwitchPreview: View {
  @State private var alertsOn = true
  @State private var soundsOn = false
  @State private var compactOn = true

  var body: some View {
    VStack(spacing: NessaSpacing.md) {
      NessaSwitch(
        "Question alerts",
        detail: "Notify when an agent waits for your answer",
        isOn: $alertsOn
      )
      NessaSwitch("Play sound on completion", isOn: $soundsOn)
      HStack {
        Text("Compact standalone switch")
          .nessaFont(.text)
          .foregroundStyle(NessaColor.ink)
        Spacer()
        NessaSwitch(isOn: $compactOn, accessibilityLabel: "Compact standalone switch")
      }
    }
    .padding(NessaSpacing.lg)
    .background(NessaColor.ground)
  }
}

#Preview("Switch — Dark") {
  NessaSwitchPreview()
    .preferredColorScheme(.dark)
}

#Preview("Switch — Light") {
  NessaSwitchPreview()
    .preferredColorScheme(.light)
}

#Preview("Switch — Accessibility XXL") {
  NessaSwitchPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}
