import SwiftUI

/// Where a screen is placed within the active layout shell.
public enum NessaScreenPlacement: Hashable, Sendable {
  /// Full-window screen on phone or closed Duo.
  case alone
  /// Middle list column inside an open Duo workspace.
  case list
  /// Right-hand detail column inside an open Duo workspace.
  case detail
}

private struct NessaScreenPlacementKey: EnvironmentKey {
  static let defaultValue: NessaScreenPlacement = .alone
}

private struct NessaScreenInsetsKey: EnvironmentKey {
  static let defaultValue = EdgeInsets()
}

extension EnvironmentValues {
  /// The screen placement injected by the enclosing layout shell.
  public var nessaScreenPlacement: NessaScreenPlacement {
    get { self[NessaScreenPlacementKey.self] }
    set { self[NessaScreenPlacementKey.self] = newValue }
  }

  /// The screen's real safe-area insets, for chrome drawn inside a container that ignores them.
  public var nessaScreenInsets: EdgeInsets {
    get { self[NessaScreenInsetsKey.self] }
    set { self[NessaScreenInsetsKey.self] = newValue }
  }
}

/// Standard screen title block pairing a primary heading with an optional quiet subtitle.
public struct NessaScreenTitle: View {
  private let title: String
  private let detail: String?
  private let isTabTitle: Bool

  public init(_ title: String, detail: String? = nil, isTabTitle: Bool = false) {
    self.title = title
    self.detail = detail
    self.isTabTitle = isTabTitle
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title)
        .nessaFont(isTabTitle ? .tabTitle : .pageTitle)
        .foregroundStyle(NessaColor.ink)
        .lineLimit(1)
      if let detail, !detail.isEmpty {
        Text(detail)
          .nessaFont(.age)
          .foregroundStyle(NessaColor.quietInk)
          .lineLimit(1)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }
}

/// Slot-based screen container that adapts its header, margins, and footer to
/// ``NessaScreenPlacement`` (`.alone`, `.list`, or `.detail`) and ``NessaMetrics``.
///
/// Screens place their content inside `NessaScreenFrame` and never read safe areas
/// or Duo clock geometry directly.
public struct NessaScreenFrame<Title: View, Trailing: View, Content: View, Foot: View>: View {
  @Environment(\.nessaScreenPlacement) private var placement
  @Environment(\.nessaScreenInsets) private var screenInsets
  @Environment(\.nessaMetrics) private var metrics

  private let back: (() -> Void)?
  private let title: Title
  private let trailing: Trailing
  private let content: Content
  private let foot: Foot

  public init(
    back: (() -> Void)? = nil,
    @ViewBuilder title: () -> Title,
    @ViewBuilder trailing: () -> Trailing,
    @ViewBuilder content: () -> Content,
    @ViewBuilder foot: () -> Foot
  ) {
    self.back = back
    self.title = title()
    self.trailing = trailing()
    self.content = content()
    self.foot = foot()
  }

  public var body: some View {
    VStack(spacing: 0) {
      header
      content
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      if Foot.self != EmptyView.self {
        foot
      }
    }
    .background(NessaColor.ground)
    .modifier(ColumnNavBarModifier(hidden: placement != .alone))
  }

  private var header: some View {
    HStack(spacing: NessaSpacing.xs) {
      if let back {
        NessaIconButton(.chevronLeft, variant: .quiet, accessibilityLabel: "Back", action: back)
      }

      title
        .frame(maxWidth: .infinity, alignment: .leading)

      if Trailing.self != EmptyView.self {
        HStack(spacing: NessaSpacing.xs) {
          trailing
        }
      }
    }
    .padding(.horizontal, horizontalMargin)
    .padding(.trailing, detailClockTrailingInset)
    .padding(.top, headerTopPadding)
    .frame(minHeight: headerMinHeight, alignment: .center)
    .zIndex(1)
  }

  private var horizontalMargin: CGFloat {
    switch placement {
    case .alone, .list: metrics.pageMargin
    case .detail: metrics.detailMargin
    }
  }

  private var headerTopPadding: CGFloat {
    switch placement {
    case .alone: NessaSpacing.xs
    case .list, .detail: max(WorkScreenStyle.titleTop, screenInsets.top)
    }
  }

  private var headerMinHeight: CGFloat {
    switch placement {
    case .alone: NessaSpacing.minTapTarget
    case .list, .detail: WorkScreenStyle.titleHeight
    }
  }

  private var detailClockTrailingInset: CGFloat {
    placement == .detail ? WorkScreenStyle.titleTrailing(screenInsets) : 0
  }
}

private struct ColumnNavBarModifier: ViewModifier {
  let hidden: Bool

  func body(content: Content) -> some View {
    if hidden {
      content
        .navigationTitle("")
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    } else {
      content
    }
  }
}

// MARK: - Convenience Initializers

extension NessaScreenFrame where Foot == EmptyView {
  public init(
    back: (() -> Void)? = nil,
    @ViewBuilder title: () -> Title,
    @ViewBuilder trailing: () -> Trailing,
    @ViewBuilder content: () -> Content
  ) {
    self.init(back: back, title: title, trailing: trailing, content: content) { EmptyView() }
  }
}

extension NessaScreenFrame where Trailing == EmptyView {
  public init(
    back: (() -> Void)? = nil,
    @ViewBuilder title: () -> Title,
    @ViewBuilder content: () -> Content,
    @ViewBuilder foot: () -> Foot
  ) {
    self.init(back: back, title: title, trailing: { EmptyView() }, content: content, foot: foot)
  }
}

extension NessaScreenFrame where Trailing == EmptyView, Foot == EmptyView {
  public init(
    back: (() -> Void)? = nil,
    @ViewBuilder title: () -> Title,
    @ViewBuilder content: () -> Content
  ) {
    self.init(back: back, title: title, trailing: { EmptyView() }, content: content) { EmptyView() }
  }
}

extension NessaScreenFrame where Title == NessaScreenTitle {
  public init(
    _ title: String,
    detail: String? = nil,
    isTabTitle: Bool = false,
    back: (() -> Void)? = nil,
    @ViewBuilder trailing: () -> Trailing,
    @ViewBuilder content: () -> Content,
    @ViewBuilder foot: () -> Foot
  ) {
    self.init(
      back: back,
      title: { NessaScreenTitle(title, detail: detail, isTabTitle: isTabTitle) },
      trailing: trailing,
      content: content,
      foot: foot
    )
  }
}

extension NessaScreenFrame where Title == NessaScreenTitle, Foot == EmptyView {
  public init(
    _ title: String,
    detail: String? = nil,
    isTabTitle: Bool = false,
    back: (() -> Void)? = nil,
    @ViewBuilder trailing: () -> Trailing,
    @ViewBuilder content: () -> Content
  ) {
    self.init(
      title,
      detail: detail,
      isTabTitle: isTabTitle,
      back: back,
      trailing: trailing,
      content: content
    ) { EmptyView() }
  }
}

extension NessaScreenFrame where Title == NessaScreenTitle, Trailing == EmptyView {
  public init(
    _ title: String,
    detail: String? = nil,
    isTabTitle: Bool = false,
    back: (() -> Void)? = nil,
    @ViewBuilder content: () -> Content,
    @ViewBuilder foot: () -> Foot
  ) {
    self.init(
      title,
      detail: detail,
      isTabTitle: isTabTitle,
      back: back,
      trailing: { EmptyView() },
      content: content,
      foot: foot
    )
  }
}

extension NessaScreenFrame
where Title == NessaScreenTitle, Trailing == EmptyView, Foot == EmptyView {
  public init(
    _ title: String,
    detail: String? = nil,
    isTabTitle: Bool = false,
    back: (() -> Void)? = nil,
    @ViewBuilder content: () -> Content
  ) {
    self.init(
      title,
      detail: detail,
      isTabTitle: isTabTitle,
      back: back,
      trailing: { EmptyView() },
      content: content
    ) { EmptyView() }
  }
}

// MARK: - Previews

#Preview("ScreenFrame — Alone (Dark)") {
  NessaScreenFrame("Today", isTabTitle: true) {
    NessaIconButton(.search, variant: .filled, accessibilityLabel: "Search") {}
  } content: {
    VStack {
      Text("Screen content")
        .nessaFont(.text)
        .foregroundStyle(NessaColor.quietInk)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  } foot: {
    Text("Footer bar")
      .nessaFont(.secondLine)
      .foregroundStyle(NessaColor.quietInk)
      .frame(maxWidth: .infinity)
      .padding(NessaSpacing.md)
      .background(NessaColor.surface)
  }
  .preferredColorScheme(.dark)
}

#Preview("ScreenFrame — Detail (Light)") {
  NessaScreenFrame("Auth refactor", detail: "Claude · 3m ago", back: {}) {
    NessaIconButton(.details, variant: .quiet, accessibilityLabel: "Chat details") {}
  } content: {
    VStack {
      Text("Detail column content")
        .nessaFont(.text)
        .foregroundStyle(NessaColor.quietInk)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
  .environment(\.nessaScreenPlacement, .detail)
  .environment(\.nessaMetrics, .duo)
  .preferredColorScheme(.light)
}
