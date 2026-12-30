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

private struct NessaPushedKey: EnvironmentKey {
  static let defaultValue = false
}

private struct NessaEmbeddedKey: EnvironmentKey {
  static let defaultValue = false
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

  /// Whether the screen stands under the system's own Back, whose bar then holds its title.
  public var nessaPushed: Bool {
    get { self[NessaPushedKey.self] }
    set { self[NessaPushedKey.self] = newValue }
  }

  /// Whether the screen stands inside another one's frame, which already says where the person
  /// is: it then brings its content and its buttons, not its title.
  public var nessaEmbedded: Bool {
    get { self[NessaEmbeddedKey.self] }
    set { self[NessaEmbeddedKey.self] = newValue }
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
  @Environment(\.nessaScreenPlacement) private var placement
  @Environment(\.nessaPushed) private var pushed

  public init(_ title: String, detail: String? = nil, isTabTitle: Bool = false) {
    self.title = title
    self.detail = detail
    self.isTabTitle = isTabTitle
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title)
        .nessaFont(role)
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

  /// Smaller where the title names one opened thing beside a list, or stands in the bar.
  private var role: NessaTypeRole {
    if placement == .detail || pushed { return .question }
    return isTabTitle ? .tabTitle : .pageTitle
  }
}

/// The container of every screen: a title line with the screen's own buttons, the content, and
/// an optional foot. Alone it is the phone's page; on an opened Duo it stands in its column.
///
/// Screens place their content inside `NessaScreenFrame` and never read safe areas or the Duo's
/// clock themselves.
public struct NessaScreenFrame<Title: View, Trailing: View, Content: View, Foot: View>: View {
  @Environment(\.nessaScreenPlacement) private var placement
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.nessaPushed) private var pushed
  @Environment(\.nessaEmbedded) private var embedded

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
    Group {
      switch placement {
      case .alone where embedded:
        framed.toolbar { ToolbarItemGroup(placement: .automatic) { trailing } }
      case .alone where pushed: underSystemBar
      case .alone: page
      case .list:
        NessaListColumn { named } trailing: { buttons } content: { framed }
      case .detail:
        NessaDetailColumn {
          HStack(spacing: NessaSpacing.xs) {
            named.frame(maxWidth: .infinity, alignment: .leading)
            buttons
          }
        } content: {
          framed
        }
      }
    }
    .background(NessaColor.ground)
  }

  private var framed: some View {
    VStack(spacing: 0) {
      content.frame(maxWidth: .infinity, maxHeight: .infinity)
      foot
    }
  }

  private var page: some View {
    VStack(spacing: 0) {
      HStack(spacing: NessaSpacing.xs) {
        named.frame(maxWidth: .infinity, alignment: .leading)
        buttons
      }
      .padding(.horizontal, metrics.pageMargin)
      .padding(.top, NessaSpacing.xs)
      .frame(minHeight: NessaSpacing.minTapTarget)
      .zIndex(1)
      framed
    }
    .modifier(ColumnBarHidden())
  }

  private var underSystemBar: some View {
    framed
      .navigationTitle("")
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        NessaLeadingBarItem { title }
        ToolbarItemGroup(placement: .automatic) { trailing }
      }
  }

  private var named: some View {
    HStack(spacing: NessaSpacing.xs) {
      if let back {
        NessaIconButton(.chevronLeft, variant: .quiet, accessibilityLabel: "Back", action: back)
      }
      title
    }
  }

  private var buttons: some View { HStack(spacing: NessaSpacing.xs) { trailing } }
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
