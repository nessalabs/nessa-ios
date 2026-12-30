import SwiftUI

/// The left column of an opened Duo: a title line, rows that scroll, and a foot that stays.
/// It keeps clear of the screen's edges itself.
public struct NessaSidebarFrame<Title: View, Rows: View, Foot: View>: View {
  private let onHide: (() -> Void)?
  private let title: Title
  private let rows: Rows
  private let foot: Foot
  @Environment(\.nessaScreenInsets) private var insets

  /// `onHide` puts the sidebar away; nil where it slides over the columns instead.
  public init(
    onHide: (() -> Void)?, @ViewBuilder title: () -> Title, @ViewBuilder rows: () -> Rows,
    @ViewBuilder foot: () -> Foot
  ) {
    self.onHide = onHide
    self.title = title()
    self.rows = rows()
    self.foot = foot()
  }

  public var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        title.frame(maxWidth: .infinity, alignment: .leading)
        if let onHide {
          NessaActionButtons(
            [NessaAction("Hide sidebar", icon: .sidebar, run: onHide)], in: .title)
        }
      }
      .padding(.leading, NessaSidebarStyle.words)
      .padding(.trailing, NessaSpacing.sm)
      .frame(height: WorkScreenStyle.titleHeight)
      .padding(.top, WorkScreenStyle.titleTop)
      .frame(minHeight: insets.top, alignment: .top)

      ScrollView {
        VStack(alignment: .leading, spacing: 0) { rows }
          .padding(.horizontal, NessaSidebarStyle.edge)
          .padding(.bottom, NessaSpacing.md)
      }
      .scrollIndicators(.hidden)
      .scrollBounceBehavior(.basedOnSize)

      foot
        .padding(.horizontal, NessaSidebarStyle.edge)
        .padding(.top, NessaSpacing.xs)
        .padding(.bottom, max(insets.bottom, NessaSpacing.md))
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(NessaColor.ground.ignoresSafeArea())
    .ignoresSafeArea(.container, edges: .vertical)
  }
}

/// One place in the sidebar: its mark, its name, and how much waits there.
public struct NessaSidebarRow<Mark: View>: View {
  private let title: String
  private let count: Int
  private let asks: Bool
  private let lit: Bool
  private let mark: Mark
  private let action: () -> Void

  public init(
    _ title: String, count: Int = 0, asks: Bool = false, lit: Bool,
    action: @escaping () -> Void, @ViewBuilder mark: () -> Mark
  ) {
    self.title = title
    self.count = count
    self.asks = asks
    self.lit = lit
    self.action = action
    self.mark = mark()
  }

  public var body: some View {
    Button(action: action) {
      HStack(spacing: NessaSpacing.sm) {
        mark.frame(width: NessaSidebarStyle.mark)
        Text(title)
          .nessaFont(.text)
          .foregroundStyle(NessaColor.ink)
          .lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .leading)
        if count > 0 { NessaCountLabel(count) }
        if asks {
          NessaIcon(.question, size: NessaSidebarStyle.asks).foregroundStyle(NessaColor.quietInk)
        }
      }
      .padding(.horizontal, NessaSidebarStyle.words - NessaSidebarStyle.edge)
      .frame(minHeight: NessaSidebarStyle.row)
      .background(
        lit ? NessaColor.selected : .clear,
        in: RoundedRectangle(cornerRadius: NessaRadius.control, style: .continuous))
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel(spoken)
    .accessibilityAddTraits(lit ? .isSelected : [])
  }

  private var spoken: String {
    let parts: [String?] = [
      title, count > 0 ? "\(count) waiting" : nil, asks ? "waiting on you" : nil,
    ]
    return parts.compactMap { $0 }.joined(separator: ", ")
  }
}

/// The name of a group of places in the sidebar.
public struct NessaSidebarHeading: View {
  private let title: String
  public init(_ title: String) { self.title = title }
  public var body: some View {
    Text(title)
      .nessaFont(.age)
      .foregroundStyle(NessaColor.quietInk)
      .padding(.horizontal, NessaSidebarStyle.words - NessaSidebarStyle.edge)
      .padding(.top, NessaSpacing.lg)
      .padding(.bottom, NessaSpacing.xs)
      .accessibilityAddTraits(.isHeader)
  }
}

private enum NessaSidebarStyle {
  /// Where the lit ground of a row starts, and where its words do.
  static let edge: CGFloat = 12
  static let words: CGFloat = 22
  static let mark: CGFloat = 22
  static let asks: CGFloat = 16
  static let row: CGFloat = 38
}

#Preview("Sidebar — Dark") {
  NessaSidebarFrame(onHide: {}) {
    Text("Nessa").nessaFont(.tabTitle).foregroundStyle(NessaColor.ink)
  } rows: {
    NessaSidebarRow("Today", count: 3, lit: true, action: {}) { NessaIcon(.today, size: 18) }
    NessaSidebarRow("Tasks", lit: false, action: {}) { NessaIcon(.tasks, size: 18) }
    NessaSidebarHeading("Projects")
    NessaSidebarRow("Desktop app", asks: true, lit: false, action: {}) {
      NessaLetterTile("Desktop app")
    }
  } foot: {
    NessaMainButton("New chat", icon: .plus, isFullWidth: false) {}
  }
  .environment(\.nessaMetrics, .duo)
  .environment(\.nessaScreenInsets, EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84))
  .frame(width: 220, height: 669)
  .preferredColorScheme(.dark)
}
