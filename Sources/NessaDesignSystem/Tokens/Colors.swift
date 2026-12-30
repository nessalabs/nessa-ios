import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension Color {
  public init(hex: UInt, opacity: Double = 1) {
    self.init(
      .sRGB,
      red: Double((hex >> 16) & 255) / 255,
      green: Double((hex >> 8) & 255) / 255,
      blue: Double(hex & 255) / 255,
      opacity: opacity
    )
  }
}

/// Semantic color tokens for Nessa across dark and light appearances.
///
/// The palette is neutral gray by default; color is reserved for the person's own
/// messages, switches, diff additions/removals, errors, warnings, and agent marks.
public enum NessaColor {
  // MARK: - Core Surfaces & Ink

  /// Behind everything (`#0A0A0A` dark, `#FFFFFF` light).
  public static let ground = dynamic(dark: 0x0A0A0A, light: 0xFFFFFF)

  /// Cards, tab strips, and fields (`#171717` dark, `#F5F5F5` light).
  public static let surface = dynamic(dark: 0x171717, light: 0xF5F5F5)

  /// Quiet buttons and avatars (`#262626` dark, `#E8E8EA` light).
  public static let control = dynamic(dark: 0x262626, light: 0xE8E8EA)

  /// Primary text and the New button's ground (`#FAFAFA` dark, `#0A0A0A` light).
  public static let ink = dynamic(dark: 0xFAFAFA, light: 0x0A0A0A)

  /// Second lines, ages, and group titles (`#A1A1A1` dark, `#6B6B6E` light).
  public static let quietInk = dynamic(dark: 0xA1A1A1, light: 0x6B6B6E)

  /// Between columns and property rows (white 8% dark, black 8% light).
  public static let hairline = dynamic(
    dark: 0xFFFFFF, darkOpacity: 0.08,
    light: 0x000000, lightOpacity: 0.08
  )

  // MARK: - Selection, Controls & Sheets

  /// The row that is open beside the list (`#232325` dark, `#EDEDEE` light).
  public static let selected = dynamic(dark: 0x232325, light: 0xEDEDEE)

  /// The chosen segment or tab (`#3A3A3C` dark, `#FFFFFF` light).
  public static let lit = dynamic(dark: 0x3A3A3C, light: 0xFFFFFF)

  /// An answer on a question card (`#1F1F21` dark, `#FFFFFF` light).
  public static let option = dynamic(dark: 0x1F1F21, light: 0xFFFFFF)

  /// The chosen answer on a question card (`#2F2F32` dark, `#E2E2E5` light).
  public static let optionChosen = dynamic(dark: 0x2F2F32, light: 0xE2E2E5)

  /// Sheets and floating panels (`#141415` dark, `#FFFFFF` light).
  public static let sheet = dynamic(dark: 0x141415, light: 0xFFFFFF)

  // MARK: - Semantic Status & Diffs

  /// Added lines and passed checks (`#57C27A` dark, `#23804A` light).
  public static let added = dynamic(dark: 0x57C27A, light: 0x23804A)

  /// Background wash for added lines (`#57C27A` at 13% dark, `#E2F4E8` light).
  public static let addedWash = dynamic(
    dark: 0x57C27A, darkOpacity: 0.13,
    light: 0xE2F4E8, lightOpacity: 1
  )

  /// Removed lines and failed checks (`#F0716B` dark, `#C8382F` light).
  public static let removed = dynamic(dark: 0xF0716B, light: 0xC8382F)

  /// Background wash for removed lines (`#F0716B` at 13% dark, `#FBE6E4` light).
  public static let removedWash = dynamic(
    dark: 0xF0716B, darkOpacity: 0.13,
    light: 0xFBE6E4, lightOpacity: 1
  )

  /// The person's messages and switches (`#0071E3`).
  public static let accent = Color(hex: 0x0071E3)

  /// Deeper step of the accent for the foot of the sent bubble's gradient (`#0058C4`).
  public static let accentDeep = Color(hex: 0x0058C4)

  /// Text and icons rendered on top of ``accent`` / ``accentDeep`` surfaces (`#FFFFFF`).
  public static let onAccent = Color(hex: 0xFFFFFF)

  /// The accent rendered as text or an icon (`#5AAAFF` dark, `#0058C4` light).
  public static let accentInk = dynamic(dark: 0x5AAAFF, light: 0x0058C4)

  /// Under what floats over a screen; the light ground needs less of it.
  public static let shadow = dynamic(
    dark: 0x000000, darkOpacity: 0.5, light: 0x000000, lightOpacity: 0.16)

  /// Destructive actions and error states (`#FF6668` dark, `#C8382F` light).
  public static let destructive = dynamic(dark: 0xFF6668, light: 0xC8382F)

  /// Warm amber for threads waiting on the person's decision or input.
  public static let warning = dynamic(dark: 0xF5B942, light: 0x9A6200)

  /// The composer rim's light: a monochrome trail fading out behind a bright head.
  public static let rim: [Color] = [
    ink.opacity(0.02),
    ink.opacity(0.08),
    ink.opacity(0.18),
    ink.opacity(0.32),
    ink.opacity(0.55),
    ink,
  ]

  /// The agent hue wheel (`AGENT_HUES`), in degrees.
  public static let agentHues: [Double] = [25, 195, 300, 340]

  // MARK: - Compatibility Aliases

  /// Alias for ``ground``.
  public static let background = ground
  /// Alias for ``surface``.
  public static let card = surface
  /// Alias for ``control``.
  public static let muted = control
  /// Alias for ``ink``.
  public static let foreground = ink
  /// Alias for ``quietInk``.
  public static let mutedForeground = quietInk

  // MARK: - Dynamic Color Builder

  /// A color the computer chose for words on a dark ground. In the light appearance it is
  /// darkened, never recolored, until it reads on white.
  static func words(red: UInt8, green: UInt8, blue: UInt8) -> Color {
    let parts = [red, green, blue].map { Double($0) / 255 }
    let shares: [Double] = [0.2126, 0.7152, 0.0722]
    let light = zip(shares, parts).reduce(0.0) { sum, part in sum + part.0 * pow(part.1, 2.2) }
    let step = light > readableLight ? pow(readableLight / light, 1 / 2.2) : 1
    func hex(_ step: Double) -> UInt {
      parts.reduce(UInt(0)) { whole, part in whole * 256 + UInt((part * step * 255).rounded()) }
    }
    return dynamic(dark: hex(1), light: hex(step))
  }
  /// The most light a word may give off and still stand 4.5 to 1 against white.
  private static let readableLight = 0.18

  static func dynamic(
    dark: UInt,
    darkOpacity: Double = 1,
    light: UInt,
    lightOpacity: Double = 1
  ) -> Color {
    #if canImport(UIKit)
    Color(
      uiColor: UIColor { traits in
        let isDark = traits.userInterfaceStyle == .dark
        return platformColor(
          hex: isDark ? dark : light,
          alpha: isDark ? darkOpacity : lightOpacity
        )
      }
    )
    #elseif canImport(AppKit)
    Color(
      nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return platformColor(
          hex: isDark ? dark : light,
          alpha: isDark ? darkOpacity : lightOpacity
        )
      }
    )
    #else
    Color(hex: dark, opacity: darkOpacity)
    #endif
  }

  #if canImport(UIKit)
  private static func platformColor(hex: UInt, alpha: Double) -> UIColor {
    UIColor(
      red: CGFloat((hex >> 16) & 255) / 255,
      green: CGFloat((hex >> 8) & 255) / 255,
      blue: CGFloat(hex & 255) / 255,
      alpha: CGFloat(alpha)
    )
  }
  #elseif canImport(AppKit)
  private static func platformColor(hex: UInt, alpha: Double) -> NSColor {
    NSColor(
      srgbRed: CGFloat((hex >> 16) & 255) / 255,
      green: CGFloat((hex >> 8) & 255) / 255,
      blue: CGFloat(hex & 255) / 255,
      alpha: CGFloat(alpha)
    )
  }
  #endif
}
