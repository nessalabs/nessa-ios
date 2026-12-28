import SwiftUI

private struct NessaClockWideKey: EnvironmentKey { static let defaultValue = false }
private struct NessaScreenInsetsKey: EnvironmentKey {
  static let defaultValue = EdgeInsets()
}

extension EnvironmentValues {
  /// The screen's real safe-area insets, for chrome drawn inside a container that ignores them.
  public var nessaScreenInsets: EdgeInsets {
    get { self[NessaScreenInsetsKey.self] }
    set { self[NessaScreenInsetsKey.self] = newValue }
  }
  /// The app has a card up, which an opened Duo draws beside its clock.
  public var nessaClockWide: Bool {
    get { self[NessaClockWideKey.self] }
    set { self[NessaClockWideKey.self] = newValue }
  }
}

/// Measures and styling for the home screen's monochrome bottom icon tab bar.
public enum NessaHomeTabBarStyle {
  public static let height: CGFloat = 44
  public static let iconSize: CGFloat = 22
  /// The chosen tab's line icon reads a touch heavier than the others.
  public static let activeStroke: CGFloat = 1.8
  public static let pillWidth: CGFloat = 68
  public static let pillHeight: CGFloat = 40
  public static let horizontalPadding: CGFloat = NessaSpacing.lg
  public static let topPadding: CGFloat = 0
  /// Bottom padding where the screen reports no home-indicator inset.
  public static let bottomPadding: CGFloat = NessaSpacing.xs
  /// How far the bar may sit into the home-indicator inset; the indicator itself stays clear.
  public static let homeIndicatorOverlap: CGFloat = NessaSpacing.xs
  public static let activeFill: Color = NessaColor.muted
  public static let activeInk: Color = NessaColor.foreground
  public static let inactiveInk: Color = NessaColor.mutedForeground
}

/// A clean, full-width monochrome icon-only bottom tab bar for Home, drawn in Nessa's own
/// line icons: the chosen tab lit with a slightly heavier stroke on a sliding muted capsule.
public struct NessaHomeTabBar<ID: Hashable>: View {
  public struct Item: Identifiable {
    public let id: ID
    public let icon: NessaIconName
    public let label: String

    public init(id: ID, icon: NessaIconName, label: String) {
      self.id = id
      self.icon = icon
      self.label = label
    }
  }

  private let items: [Item]
  @Binding private var selection: ID
  @Namespace private var activePill
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.nessaScreenInsets) private var screenInsets

  public init(_ items: [Item], selection: Binding<ID>) {
    self.items = items
    _selection = selection
  }

  public var body: some View {
    HStack(spacing: 0) {
      ForEach(items) { item in
        let chosen = item.id == selection
        Button {
          if chosen {
            selection = item.id
          } else {
            withAnimation(reduceMotion ? nil : NessaMotion.morph) {
              selection = item.id
            }
          }
        } label: {
          ZStack {
            if chosen {
              Capsule()
                .fill(NessaHomeTabBarStyle.activeFill)
                .frame(
                  width: NessaHomeTabBarStyle.pillWidth,
                  height: NessaHomeTabBarStyle.pillHeight
                )
                .matchedGeometryEffect(id: "activeTab", in: activePill)
            }
            NessaIcon(
              item.icon, size: NessaHomeTabBarStyle.iconSize,
              weight: chosen ? NessaHomeTabBarStyle.activeStroke : NessaIconStyle.stroke
            )
            .foregroundStyle(
              chosen ? NessaHomeTabBarStyle.activeInk : NessaHomeTabBarStyle.inactiveInk
            )
          }
          .frame(maxWidth: .infinity)
          .frame(height: NessaHomeTabBarStyle.height)
          .contentShape(Rectangle())
        }
        .buttonStyle(.nessaPress)
        .accessibilityLabel(item.label)
        .accessibilityAddTraits(chosen ? .isSelected : [])
      }
    }
    .padding(.horizontal, NessaHomeTabBarStyle.horizontalPadding)
    .padding(.top, NessaHomeTabBarStyle.topPadding)
    .padding(.bottom, bottomPadding)
    .sensoryFeedback(.selection, trigger: selection)
  }

  /// Clears the home indicator on Face ID phones, sitting a little into its inset as the
  /// system tab bar does; falls back to a small margin where there is no inset.
  private var bottomPadding: CGFloat {
    max(
      NessaHomeTabBarStyle.bottomPadding,
      screenInsets.bottom - NessaHomeTabBarStyle.homeIndicatorOverlap)
  }
}
