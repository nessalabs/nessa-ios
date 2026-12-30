import SwiftUI

/// A group of settings rows on one card. Rows are separated with `NessaSettingsDivider`.
public struct NessaSettingsCard<Content: View>: View {
  private let content: Content
  public init(@ViewBuilder content: () -> Content) { self.content = content() }
  public var body: some View {
    let shape = RoundedRectangle(cornerRadius: SettingsStyle.cardRadius, style: .continuous)
    VStack(spacing: 0) { content }
      .background(SettingsStyle.cardFill, in: shape)
      .clipShape(shape)
  }
}

/// The hairline between two rows of a card, inset to where the row's title starts.
public struct NessaSettingsDivider: View {
  private let inset: CGFloat
  public init(inset: CGFloat = SettingsStyle.dividerInset) { self.inset = inset }
  public var body: some View {
    Rectangle().fill(SettingsStyle.divider).frame(height: SettingsStyle.dividerHeight)
      .padding(.leading, inset)
  }
}

/// The small dot beside a device's status: lit while connected, dim while not.
public struct NessaPresenceDot: View {
  private let state: NessaPresence
  public init(_ state: NessaPresence) { self.state = state }
  public var body: some View {
    Circle()
      .fill(color)
      .frame(width: SettingsStyle.presenceDot, height: SettingsStyle.presenceDot)
      .shadow(
        color: state == .connected ? SettingsStyle.presenceGlow : .clear,
        radius: SettingsStyle.presenceGlowRadius)
      .accessibilityHidden(true)
  }
  private var color: Color {
    switch state {
    case .connected: return SettingsStyle.presenceOn
    case .reconnecting: return SettingsStyle.presenceWaiting
    case .disconnected: return SettingsStyle.presenceOff
    case .error: return SettingsStyle.presenceError
    }
  }
}

/// A graphite disc holding a monogram or a thin symbol: the account's avatar, an
/// organization's badge.
public struct NessaGraphiteDisc: View {
  public enum Mark: Equatable {
    case monogram(String)
    case symbol(String)
  }
  private let mark: Mark
  private let size: CGFloat
  private let lifted: Bool
  public init(_ mark: Mark, size: CGFloat, lifted: Bool = false) {
    self.mark = mark
    self.size = size
    self.lifted = lifted
  }
  public var body: some View {
    ZStack {
      Circle().fill(
        AngularGradient(
          colors: SettingsStyle.discGradient, center: .center,
          angle: .degrees(SettingsStyle.discGradientAngle)))
      Circle().fill(
        RadialGradient(
          colors: [SettingsStyle.discSheen, .clear], center: UnitPoint(x: 0.3, y: 0.2),
          startRadius: 0, endRadius: size * 0.6))
      switch mark {
      case .monogram(let letter):
        Text(letter)
          .font(.system(size: size * SettingsStyle.discMonogramScale, weight: .medium))
      case .symbol(let name):
        Image(systemName: name)
          .font(.system(size: size * SettingsStyle.discSymbolScale, weight: .light))
      }
    }
    .foregroundStyle(SettingsStyle.discInk)
    .frame(width: size, height: size)
    .overlay(Circle().strokeBorder(SettingsStyle.discRim, lineWidth: SettingsStyle.discRimWidth))
    .shadow(
      color: lifted ? SettingsStyle.discShadow : .clear,
      radius: SettingsStyle.discShadowRadius, y: SettingsStyle.discShadowY)
    .accessibilityHidden(true)
  }
}

/// A row lights up faintly under a finger, as a grouped list's row does.
public struct NessaSettingsRowStyle: ButtonStyle {
  private let chosen: Bool
  @Environment(\.isEnabled) private var isEnabled
  public init(chosen: Bool = false) { self.chosen = chosen }
  public func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(chosen || configuration.isPressed ? SettingsStyle.rowPressed : .clear)
      .opacity(isEnabled ? 1 : NessaMotion.disabledOpacity)
  }
}

/// One thing that is on or off, checked while it is on.
public struct NessaSettingsCheckRow: View {
  private let title: String
  private let checked: Bool
  private let action: () -> Void
  public init(_ title: String, checked: Bool, action: @escaping () -> Void) {
    self.title = title
    self.checked = checked
    self.action = action
  }
  public var body: some View {
    Button(action: action) {
      HStack(spacing: SettingsStyle.rowGap) {
        Text(title)
          .font(SettingsStyle.rowTitle)
          .tracking(SettingsStyle.rowTitleTracking)
          .foregroundStyle(NessaColor.foreground)
          .multilineTextAlignment(.leading)
        Spacer(minLength: NessaSpacing.xs)
        NessaIcon(.check, size: WorkStyle.rowIcon)
          .foregroundStyle(NessaColor.accentInk)
          .opacity(checked ? 1 : 0)
      }
      .padding(.horizontal, SettingsStyle.rowHorizontal)
      .padding(.vertical, SettingsStyle.rowVertical)
      .frame(maxWidth: .infinity, minHeight: SettingsStyle.rowHeight, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(NessaSettingsRowStyle())
    .sensoryFeedback(.selection, trigger: checked)
    .accessibilityAddTraits(.isToggle)
    .accessibilityValue(checked ? "On" : "Off")
  }
}

/// One single-line settings row: an optional thin symbol, the title, a quiet value on the
/// trailing edge (with a presence dot when it is a status), and a chevron when it opens a page.
/// When both do not fit, the longer of the title and the value is the one cut short.
public struct NessaSettingsRow: View {
  public enum Role { case standard, destructive }
  private let title: String
  private let symbol: String?
  private let value: String?
  private let monospacedValue: Bool
  private let presence: NessaPresence?
  private let role: Role
  private let busy: Bool
  private let chosen: Bool
  private let action: (() -> Void)?

  public init(
    _ title: String, symbol: String? = nil, value: String? = nil,
    monospacedValue: Bool = false, presence: NessaPresence? = nil,
    role: Role = .standard, busy: Bool = false, chosen: Bool = false,
    action: (() -> Void)? = nil
  ) {
    self.title = title
    self.symbol = symbol
    self.value = value
    self.monospacedValue = monospacedValue
    self.presence = presence
    self.role = role
    self.busy = busy
    self.chosen = chosen
    self.action = action
  }

  public var body: some View {
    if let action {
      Button(action: action) { content }
        .buttonStyle(NessaSettingsRowStyle(chosen: chosen))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    } else {
      content.accessibilityElement(children: .combine)
    }
  }

  private var content: some View {
    HStack(spacing: SettingsStyle.rowGap) {
      if let symbol {
        Image(systemName: symbol)
          .font(SettingsStyle.symbol)
          .foregroundStyle(SettingsStyle.symbolInk)
          .frame(width: SettingsStyle.symbolSlot, height: SettingsStyle.symbolSlot)
          .accessibilityHidden(true)
      }
      Text(title)
        .font(SettingsStyle.rowTitle)
        .tracking(SettingsStyle.rowTitleTracking)
        .foregroundStyle(role == .destructive ? NessaColor.destructive : NessaColor.foreground)
        .lineLimit(1)
        .layoutPriority(1)
      Spacer(minLength: NessaSpacing.xs)
      if busy {
        ProgressView().controlSize(.small)
      } else if value != nil || presence != nil {
        HStack(spacing: SettingsStyle.valueGap) {
          if let presence { NessaPresenceDot(presence) }
          if let value {
            Text(value)
              .font(monospacedValue ? SettingsStyle.rowValueMono : SettingsStyle.rowValue)
              .foregroundStyle(SettingsStyle.valueInk)
              .lineLimit(1)
              .truncationMode(monospacedValue ? .middle : .tail)
          }
        }
      }
      if action != nil && role == .standard {
        Image(systemName: "chevron.right")
          .font(SettingsStyle.chevron)
          .foregroundStyle(SettingsStyle.chevronInk)
          .padding(.leading, SettingsStyle.chevronGap)
          .accessibilityHidden(true)
      }
    }
    .padding(.horizontal, SettingsStyle.rowHorizontal)
    .padding(.vertical, SettingsStyle.rowVertical)
    .frame(maxWidth: .infinity, minHeight: SettingsStyle.rowHeight, alignment: .leading)
    .contentShape(Rectangle())
  }
}
