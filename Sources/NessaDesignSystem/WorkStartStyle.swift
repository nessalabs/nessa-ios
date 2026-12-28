import SwiftUI

/// Starting a chat: the choices above the message, and the tall message box under them.
public enum WorkStartStyle {
  public static let rowHeight: CGFloat = 52
  public static let rowIcon: CGFloat = 20
  public static let rowTitle = Font.system(.callout)
  public static let line = NessaColor.foreground.opacity(0.08)
  public static let valueWidth: CGFloat = 200
  public static let chevron: CGFloat = 16
  public static let boxRadius: CGFloat = 26
  public static let boxText = Font.system(.body)
  public static let boxTool: CGFloat = 22
  public static let mention = Font.system(.title3)
  public static let send: CGFloat = 34
}

/// One choice of a new chat: what it is about and what is chosen, one under the other where the
/// text is too large for one line. `opens` shows that a tap offers others, `leads` that it goes there.
public struct WorkChoiceRow: View {
  private let icon: NessaIconName
  private let title: String
  private let value: String
  private let opens: Bool
  private let leads: Bool
  @Environment(\.dynamicTypeSize) private var textSize
  public init(_ title: String, value: String, icon: NessaIconName, opens: Bool = true,
    leads: Bool = false
  ) {
    self.title = title
    self.value = value
    self.icon = icon
    self.opens = opens
    self.leads = leads
  }
  public var body: some View {
    let large = textSize.isAccessibilitySize
    let words =
      large
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
      : AnyLayout(HStackLayout(spacing: NessaSpacing.sm))
    HStack(spacing: WorkStyle.rowGap) {
      NessaIcon(icon, size: WorkStartStyle.rowIcon).foregroundStyle(WorkStyle.quietInk)
      words {
        Text(title).foregroundStyle(WorkStyle.ink).fixedSize(horizontal: !large, vertical: false)
        if !large { Spacer(minLength: 0) }
        Text(value).foregroundStyle(WorkStyle.quietInk)
          .lineLimit(large ? 2 : 1).truncationMode(.middle)
          .frame(maxWidth: large ? nil : WorkStartStyle.valueWidth, alignment: .trailing)
          .contentTransition(.opacity)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      NessaIcon(leads ? .chevronRight : .chevronDown, size: WorkStartStyle.chevron)
        .foregroundStyle(WorkStyle.faintInk)
        .opacity(opens || leads ? 1 : 0)
    }
    .font(WorkStartStyle.rowTitle)
    .multilineTextAlignment(.leading)
    .padding(.horizontal, NessaSpacing.xs)
    .padding(.vertical, 6)
    .frame(minHeight: WorkStartStyle.rowHeight)
    .contentShape(Rectangle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(title)
    .accessibilityValue(value)
  }
}

extension View {
  /// The tall message box: the words over a row of tools, on one plain ground.
  public func workStartBox() -> some View {
    background(
      WorkStyle.fieldFill,
      in: RoundedRectangle(cornerRadius: WorkStartStyle.boxRadius, style: .continuous))
  }
}
