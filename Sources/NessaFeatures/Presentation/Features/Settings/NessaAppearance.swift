import SwiftUI

/// User-selectable color appearance for the app, persisted via `@AppStorage(NessaAppearance.storageKey)`.
public enum NessaAppearance: String, CaseIterable, Hashable, Sendable {
  case system
  case light
  case dark

  /// `@AppStorage` key storing the raw value of the chosen appearance.
  public static let storageKey = "nessaAppearance"

  /// SwiftUI `ColorScheme` override to pass to `.preferredColorScheme(_:)`:
  /// `nil` follows the system setting.
  public var colorScheme: ColorScheme? {
    switch self {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }

  public var title: String {
    switch self {
    case .system: "System"
    case .light: "Light"
    case .dark: "Dark"
    }
  }

  public var summary: String {
    switch self {
    case .system: "Matches your device appearance automatically."
    case .light: "Always use the light neutral palette."
    case .dark: "Always use the dark neutral palette."
    }
  }
}
