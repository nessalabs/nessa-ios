import SwiftUI

/// Centered empty state with an icon, short title, optional quiet subtitle,
/// and an optional ``NessaMainButton`` action. With `refresh` it is pulled down to read again,
/// as the list it stands in for is.
public struct NessaEmptyPlace: View {
  private let icon: NessaIconName
  private let title: String
  private let subtitle: String?
  private let actionTitle: String?
  private let action: (() -> Void)?
  private let refresh: (() async -> Void)?

  public init(
    icon: NessaIconName,
    title: String,
    subtitle: String? = nil,
    actionTitle: String? = nil,
    action: (() -> Void)? = nil,
    refresh: (() async -> Void)? = nil
  ) {
    self.icon = icon
    self.title = title
    self.subtitle = subtitle
    self.actionTitle = actionTitle
    self.action = action
    self.refresh = refresh
  }

  public var body: some View {
    if refresh == nil {
      place.frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      GeometryReader { room in
        ScrollView { place.frame(maxWidth: .infinity, minHeight: room.size.height) }
          // The place may give way to a spinner meanwhile, which must not end the reading.
          .nessaPullToRefresh { await Task { await refresh?() }.value }
      }
    }
  }

  private var place: some View {
    VStack(spacing: NessaSpacing.sm) {
      NessaIcon(icon, size: 32, weight: 1.4)
        .foregroundStyle(NessaColor.quietInk)

      VStack(spacing: NessaSpacing.xxs) {
        Text(title)
          .nessaFont(.textSemibold)
          .foregroundStyle(NessaColor.ink)
          .multilineTextAlignment(.center)

        if let subtitle, !subtitle.isEmpty {
          Text(subtitle)
            .nessaFont(.secondLine)
            .foregroundStyle(NessaColor.quietInk)
            .multilineTextAlignment(.center)
        }
      }

      if let actionTitle, let action {
        NessaMainButton(actionTitle, variant: .quiet, isFullWidth: false, action: action)
          .padding(.top, NessaSpacing.xs)
      }
    }
    .padding(NessaSpacing.xl)
  }
}

/// Stands where a list will be while it is read for the first time.
public struct NessaLoadingPlace: View {
  private static let minHeight: CGFloat = 200

  public init() {}

  public var body: some View {
    ProgressView().frame(maxWidth: .infinity, minHeight: Self.minHeight)
  }
}

// MARK: - Previews

#Preview("EmptyPlace — Dark") {
  NessaEmptyPlace(
    icon: .terminal,
    title: "No terminals yet",
    subtitle: "Start a terminal to run commands on your workstation.",
    actionTitle: "New terminal"
  ) {}
  .background(NessaColor.ground)
  .preferredColorScheme(.dark)
}

#Preview("EmptyPlace — Light") {
  NessaEmptyPlace(
    icon: .file,
    title: "Open a file",
    subtitle: "Choose a file from the list to inspect its contents."
  )
  .background(NessaColor.ground)
  .preferredColorScheme(.light)
}

#Preview("EmptyPlace — Minimal") {
  NessaEmptyPlace(icon: .artifact, title: "Nothing here yet")
    .background(NessaColor.ground)
    .preferredColorScheme(.dark)
}

#Preview("EmptyPlace — Accessibility XXL") {
  NessaEmptyPlace(
    icon: .pull,
    title: "No open pull requests",
    subtitle: "Pull requests for this repository will appear here as soon as agents push a branch.",
    actionTitle: "Reload"
  ) {}
  .background(NessaColor.ground)
  .environment(\.dynamicTypeSize, .accessibility3)
  .preferredColorScheme(.dark)
}
