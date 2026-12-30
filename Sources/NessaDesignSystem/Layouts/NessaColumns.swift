import SwiftUI

/// What an opened Duo adds to the screen in one of its columns.
public struct NessaColumnChrome {
  /// In front of the title: showing the sidebar, and one step back.
  public var leading: [NessaAction]
  /// On the right edge, under the clock: the places of the project the screen belongs to.
  public var places: [NessaAction]
  /// Last on the right edge, after the screen's own actions: filling the whole width.
  public var end: [NessaAction]
  /// Whether the column has the whole width to itself.
  public var wide: Bool
  public init(
    leading: [NessaAction] = [], places: [NessaAction] = [], end: [NessaAction] = [],
    wide: Bool = false
  ) {
    self.leading = leading
    self.places = places
    self.end = end
    self.wide = wide
  }
}

private struct NessaColumnChromeKey: EnvironmentKey {
  static var defaultValue: NessaColumnChrome { NessaColumnChrome() }
}

extension EnvironmentValues {
  /// What the column around this screen adds to it; empty on a phone.
  public var nessaColumnChrome: NessaColumnChrome {
    get { self[NessaColumnChromeKey.self] }
    set { self[NessaColumnChromeKey.self] = newValue }
  }
}

/// The left or middle column of an opened Duo: the title's line with the screen's own buttons
/// at its end, and the content under it. The system's bar moves a title it can't fit into a
/// menu; this one shortens it instead.
public struct NessaListColumn<Title: View, Trailing: View, Content: View>: View {
  private let title: Title
  private let trailing: Trailing
  private let content: Content
  @Environment(\.nessaColumnChrome) private var chrome
  @Environment(\.nessaMetrics) private var metrics

  public init(
    @ViewBuilder title: () -> Title, @ViewBuilder trailing: () -> Trailing,
    @ViewBuilder content: () -> Content
  ) {
    self.title = title()
    self.trailing = trailing()
    self.content = content()
  }

  public var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        NessaActionButtons(chrome.leading, in: .title)
        title
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.leading, chrome.leading.isEmpty ? 0 : NessaSpacing.xxs)
        trailing
      }
      .padding(.leading, chrome.leading.isEmpty ? metrics.pageMargin : NessaSpacing.xs)
      .padding(.trailing, NessaSpacing.xs)
      .modifier(ColumnTitleLine())
      content.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .background(NessaColor.ground)
    .ignoresSafeArea(.container, edges: .top)
    .modifier(ColumnBarHidden())
  }
}

/// The right column of an opened Duo: the title's line, the thing under it, and the right edge
/// with the project's places and the screen's own actions.
public struct NessaDetailColumn<Title: View, Content: View>: View {
  private let actions: [NessaAction]
  private let hidden: Bool
  private let title: Title
  private let content: Content
  @Environment(\.nessaColumnChrome) private var chrome
  @Environment(\.nessaScreenInsets) private var insets

  /// `hidden` lets the title and the edge step aside while something covers the column.
  public init(
    actions: [NessaAction] = [], hidden: Bool = false, @ViewBuilder title: () -> Title,
    @ViewBuilder content: () -> Content
  ) {
    self.actions = actions
    self.hidden = hidden
    self.title = title()
    self.content = content()
  }

  public var body: some View {
    HStack(alignment: .top, spacing: 0) {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 0) {
          NessaActionButtons(chrome.leading, in: .title)
          title
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, chrome.leading.isEmpty ? 0 : NessaSpacing.xxs)
        }
        .padding(.leading, chrome.leading.isEmpty ? WorkStyle.horizontal : NessaSpacing.xs)
        .padding(.trailing, WorkStyle.horizontal + WorkScreenStyle.titleTrailing(insets))
        .modifier(ColumnTitleLine())
        .modifier(StepsAside(hidden: hidden))
        content
      }
      // Exactly the column's width, whatever the content asks for.
      .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      NessaEdgeRail(places: chrome.places, actions: actions + chrome.end)
        .modifier(StepsAside(hidden: hidden))
    }
    // With less room than the edge's icons need, such as over a keyboard, what does not fit is
    // cut at the foot: centred, here or in the row above, the title and the icons would slide up
    // and a message box at the foot would slide under the keyboard.
    .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
    .background(NessaColor.ground)
    .ignoresSafeArea(.container, edges: [.top, .trailing])
    .modifier(ColumnBarHidden())
  }
}

/// What stands in the bar's leading corner beside Back, bare: no glass of its own, and nothing
/// left in the principal place.
public struct NessaLeadingBarItem<Content: View>: ToolbarContent {
  private let maxWidth: CGFloat
  private let content: Content
  public init(
    maxWidth: CGFloat = MessagesStyle.barTitleMaxWidth, @ViewBuilder content: () -> Content
  ) {
    self.maxWidth = maxWidth
    self.content = content()
  }

  /// At its own width up to a cap: a bar item is otherwise measured narrow and the title cut
  /// to "A…", while an uncapped long title crowds the bar's buttons into an overflow menu.
  private var sized: some View {
    content.frame(maxWidth: maxWidth, alignment: .leading).fixedSize()
  }

  #if os(iOS)
    @ToolbarContentBuilder private var bare: some ToolbarContent {
      if #available(iOS 26.0, *) {
        ToolbarItem(placement: .topBarLeading) { sized }.sharedBackgroundVisibility(.hidden)
      } else {
        ToolbarItem(placement: .topBarLeading) { sized }
      }
    }
  #endif

  public var body: some ToolbarContent {
    #if os(iOS)
      #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
          // Buttons step into the overflow menu before the title does, as over a keyboard.
          ToolbarItem(placement: .topBarLeading) { sized }
            .sharedBackgroundVisibility(.hidden)
            .axisBehavior(.horizontalOnly)
            .visibilityPriority(.high)
        } else {
          bare
        }
      #else
        bare
      #endif
      ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
    #else
      ToolbarItem(placement: .navigation) { sized }
    #endif
  }
}

/// Where a column's title stands, the same in every column.
private struct ColumnTitleLine: ViewModifier {
  @Environment(\.nessaScreenInsets) private var insets
  func body(content: Content) -> some View {
    content
      .frame(height: WorkScreenStyle.titleHeight)
      .padding(.top, WorkScreenStyle.titleTop)
      .frame(minHeight: insets.top, alignment: .top)
      // What scrolls under it reaches the screen's edge: the title and its buttons stay above.
      .zIndex(1)
  }
}

private struct StepsAside: ViewModifier {
  let hidden: Bool
  func body(content: Content) -> some View {
    content.opacity(hidden ? 0 : 1).allowsHitTesting(!hidden).accessibilityHidden(hidden)
  }
}

/// For a screen that draws its own bar.
struct ColumnBarHidden: ViewModifier {
  var name = ""
  func body(content: Content) -> some View {
    content.navigationTitle(name)
      #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
      #endif
  }
}
