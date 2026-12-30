import SwiftUI

/// Dynamic Type–friendly typography tokens for Nessa.
///
/// Static `Font` properties map to SwiftUI text styles for direct use.
/// For size-aware phone vs. Duo typography that still scales with Dynamic Type,
/// apply ``SwiftUICore/View/nessaFont(_:)`` with a ``NessaTypeRole``.
public enum NessaType {
  /// Primary body text (16 pt on phone, 15 pt on Duo at default text size).
  public static let text = Font.system(.callout)
  /// Emphasized body text.
  public static let textSemibold = Font.system(.callout, weight: .semibold)
  /// Secondary line text (14 pt on phone, 13.5 pt on Duo at default text size).
  public static let secondLine = Font.system(.subheadline)
  /// Ages and counts (13 pt on phone, 12.5 pt on Duo at default text size).
  public static let age = Font.system(.footnote)
  /// Alias for ``age``, used for badge counts and metadata counters.
  public static let count = age
  /// Top-level tab title (28 pt on 36 on phone, 23 pt on 38 on Duo).
  public static let tabTitle = Font.system(.title, weight: .bold)
  /// In-page heading title (24 pt on 30 on phone, 22 pt on 28 on Duo).
  public static let pageTitle = Font.system(.title2, weight: .semibold)
  /// Question prompt text (18 pt on 24 on phone, 17 pt on 23 on Duo).
  public static let question = Font.system(.headline)
  /// Monospaced text for code, paths, and identifiers.
  public static let mono = Font.system(.footnote, design: .monospaced)
}

/// Semantic text roles that adapt to ``NessaMetrics`` and scale with Dynamic Type.
public enum NessaTypeRole: String, CaseIterable, Sendable, Hashable {
  case text
  case textSemibold
  case secondLine
  case age
  case count
  case tabTitle
  case pageTitle
  case question
  case mono

  /// Base point size at the default Dynamic Type setting for the given metrics.
  public func baseSize(in metrics: NessaMetrics) -> CGFloat {
    switch self {
    case .text, .textSemibold: metrics.textSize
    case .secondLine: metrics.secondLineSize
    case .age, .count, .mono: metrics.ageSize
    case .tabTitle: metrics.tabTitleSize
    case .pageTitle: metrics.pageTitleSize
    case .question: metrics.questionSize
    }
  }

  /// Target line height at the default Dynamic Type setting, if specified by the scale.
  public func baseLineHeight(in metrics: NessaMetrics) -> CGFloat? {
    switch self {
    case .tabTitle: metrics.tabTitleLineHeight
    case .pageTitle: metrics.pageTitleLineHeight
    case .question: metrics.questionLineHeight
    case .text, .textSemibold, .secondLine, .age, .count, .mono: nil
    }
  }

  public var relativeTextStyle: Font.TextStyle {
    switch self {
    case .text, .textSemibold: .callout
    case .secondLine: .subheadline
    case .age, .count, .mono: .footnote
    case .tabTitle: .title
    case .pageTitle: .title2
    case .question: .headline
    }
  }

  public var weight: Font.Weight {
    switch self {
    case .tabTitle: .bold
    case .pageTitle, .question, .textSemibold: .semibold
    case .text, .secondLine, .age, .count, .mono: .regular
    }
  }

  public var design: Font.Design {
    self == .mono ? .monospaced : .default
  }
}

private struct NessaRoleFontModifier: ViewModifier {
  @Environment(\.nessaMetrics) private var metrics
  let role: NessaTypeRole

  func body(content: Content) -> some View {
    ScaledRoleFontView(
      content: content,
      baseSize: role.baseSize(in: metrics),
      relativeTo: role.relativeTextStyle,
      weight: role.weight,
      design: role.design
    )
  }
}

private struct ScaledRoleFontView<Content: View>: View {
  let content: Content
  @ScaledMetric private var size: CGFloat
  let weight: Font.Weight
  let design: Font.Design

  init(
    content: Content,
    baseSize: CGFloat,
    relativeTo textStyle: Font.TextStyle,
    weight: Font.Weight,
    design: Font.Design
  ) {
    self.content = content
    _size = ScaledMetric(wrappedValue: baseSize, relativeTo: textStyle)
    self.weight = weight
    self.design = design
  }

  var body: some View {
    content.font(.system(size: size, weight: weight, design: design))
  }
}

extension View {
  /// Applies a semantic Nessa text role that follows both ``NessaMetrics`` and Dynamic Type.
  public func nessaFont(_ role: NessaTypeRole) -> some View {
    modifier(NessaRoleFontModifier(role: role))
  }
}
