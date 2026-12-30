#if DEBUG
import SwiftUI

/// Debug-only showcase of all Nessa design tokens in both dark and light appearances.
public struct TokensGalleryView: View {
  private enum MetricsChoice: String, CaseIterable, Identifiable {
    case phone = "Phone"
    case duo = "Duo"

    var id: String { rawValue }
    var metrics: NessaMetrics { self == .phone ? .phone : .duo }
  }

  @State private var metricsChoice: MetricsChoice

  public init(initialMetrics: NessaMetrics = .phone) {
    _metricsChoice = State(initialValue: initialMetrics == .duo ? .duo : .phone)
  }

  public var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: metricsChoice.metrics.groupGap) {
        Picker("Metrics", selection: $metricsChoice) {
          ForEach(MetricsChoice.allCases) { choice in
            Text(choice.rawValue).tag(choice)
          }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel("Form factor metrics")

        ColorsSection()
        TypeSection()
        SpacingSection()
        RadiiSection()
        MetricsSection()
      }
      .padding(.horizontal, metricsChoice.metrics.pageMargin)
      .padding(.vertical, NessaSpacing.md)
    }
    .background(NessaColor.ground)
    .environment(\.nessaMetrics, metricsChoice.metrics)
    .navigationTitle("Tokens")
  }
}

// MARK: - Sections

private struct GallerySectionHeader: View {
  let title: String

  var body: some View {
    Text(title)
      .nessaFont(.pageTitle)
      .foregroundStyle(NessaColor.ink)
  }
}

private struct ColorsSection: View {
  private struct Swatch: Identifiable {
    let name: String
    let role: String
    let color: Color
    var id: String { name }
  }

  private let swatches: [Swatch] = [
    Swatch(name: "ground", role: "Behind everything", color: NessaColor.ground),
    Swatch(name: "surface", role: "Cards, tab strips, fields", color: NessaColor.surface),
    Swatch(name: "control", role: "Quiet buttons, avatars", color: NessaColor.control),
    Swatch(name: "ink", role: "Primary text & primary button", color: NessaColor.ink),
    Swatch(name: "quietInk", role: "Second lines, ages, group titles", color: NessaColor.quietInk),
    Swatch(name: "hairline", role: "Column & property dividers", color: NessaColor.hairline),
    Swatch(name: "selected", role: "Open row beside list", color: NessaColor.selected),
    Swatch(name: "lit", role: "Chosen segment or tab", color: NessaColor.lit),
    Swatch(name: "option", role: "Answer on question card", color: NessaColor.option),
    Swatch(name: "optionChosen", role: "Chosen answer", color: NessaColor.optionChosen),
    Swatch(name: "sheet", role: "Sheets & floating panels", color: NessaColor.sheet),
    Swatch(name: "added", role: "Added lines, passed", color: NessaColor.added),
    Swatch(name: "addedWash", role: "Added line wash", color: NessaColor.addedWash),
    Swatch(name: "removed", role: "Removed lines, failed", color: NessaColor.removed),
    Swatch(name: "removedWash", role: "Removed line wash", color: NessaColor.removedWash),
    Swatch(name: "accent", role: "User messages & switches", color: NessaColor.accent),
    Swatch(name: "accentDeep", role: "Sent bubble gradient foot", color: NessaColor.accentDeep),
    Swatch(name: "accentInk", role: "Accent text & icons", color: NessaColor.accentInk),
    Swatch(name: "destructive", role: "Destructive actions", color: NessaColor.destructive),
    Swatch(name: "warning", role: "Waiting & caution", color: NessaColor.warning),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      GallerySectionHeader(title: "Colors")

      VStack(spacing: NessaSpacing.xs) {
        ForEach(swatches) { swatch in
          HStack(spacing: NessaSpacing.sm) {
            RoundedRectangle(cornerRadius: NessaRadius.control, style: .continuous)
              .fill(swatch.color)
              .overlay(
                RoundedRectangle(cornerRadius: NessaRadius.control, style: .continuous)
                  .strokeBorder(NessaColor.hairline, lineWidth: 1)
              )
              .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
              Text(swatch.name)
                .font(NessaType.mono)
                .foregroundStyle(NessaColor.ink)
              Text(swatch.role)
                .nessaFont(.secondLine)
                .foregroundStyle(NessaColor.quietInk)
            }

            Spacer(minLength: 0)
          }
          .padding(NessaSpacing.sm)
          .background(
            NessaColor.surface,
            in: RoundedRectangle(cornerRadius: NessaRadius.row, style: .continuous)
          )
        }
      }

      VStack(alignment: .leading, spacing: NessaSpacing.xs) {
        Text("rim")
          .font(NessaType.mono)
          .foregroundStyle(NessaColor.quietInk)
        LinearGradient(colors: NessaColor.rim, startPoint: .leading, endPoint: .trailing)
          .frame(height: 16)
          .clipShape(Capsule())
          .overlay(Capsule().strokeBorder(NessaColor.hairline, lineWidth: 1))
      }
      .padding(NessaSpacing.sm)
      .background(
        NessaColor.surface,
        in: RoundedRectangle(cornerRadius: NessaRadius.row, style: .continuous)
      )

      VStack(alignment: .leading, spacing: NessaSpacing.xs) {
        Text("agentHues")
          .font(NessaType.mono)
          .foregroundStyle(NessaColor.quietInk)
        HStack(spacing: NessaSpacing.sm) {
          ForEach(NessaColor.agentHues, id: \.self) { hue in
            VStack(spacing: NessaSpacing.xxs) {
              Circle()
                .fill(Color(hue: hue / 360, saturation: 0.65, brightness: 0.78))
                .frame(width: 32, height: 32)
              Text("\(Int(hue))°")
                .font(NessaType.mono)
                .foregroundStyle(NessaColor.quietInk)
            }
          }
        }
      }
      .padding(NessaSpacing.sm)
      .background(
        NessaColor.surface,
        in: RoundedRectangle(cornerRadius: NessaRadius.row, style: .continuous)
      )
    }
  }
}

private struct TypeSection: View {
  @Environment(\.nessaMetrics) private var metrics

  var body: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      GallerySectionHeader(title: "Type")

      VStack(alignment: .leading, spacing: NessaSpacing.sm) {
        ForEach(NessaTypeRole.allCases, id: \.self) { role in
          VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
            HStack {
              Text(role.rawValue)
                .font(NessaType.mono)
                .foregroundStyle(NessaColor.quietInk)
              Spacer()
              Text(sizeLabel(for: role))
                .font(NessaType.mono)
                .foregroundStyle(NessaColor.quietInk)
            }

            Text(sampleText(for: role))
              .nessaFont(role)
              .foregroundStyle(NessaColor.ink)
          }
          .padding(NessaSpacing.sm)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(
            NessaColor.surface,
            in: RoundedRectangle(cornerRadius: NessaRadius.row, style: .continuous)
          )
        }
      }
    }
  }

  private func sizeLabel(for role: NessaTypeRole) -> String {
    let base = formatPoints(role.baseSize(in: metrics))
    if let lineHeight = role.baseLineHeight(in: metrics) {
      return "\(base) / \(formatPoints(lineHeight))"
    }
    return "\(base) pt"
  }

  private func sampleText(for role: NessaTypeRole) -> String {
    switch role {
    case .tabTitle: "Today"
    case .pageTitle: "Reviewing changes"
    case .question: "Should I merge the token refactor into ios-v2?"
    case .text: "Agents are updating the design tokens and previews."
    case .textSemibold: "Design tokens ready for verification"
    case .secondLine: "Updated 12 files across NessaDesignSystem"
    case .age: "3m ago"
    case .count: "+13"
    case .mono: "Sources/NessaDesignSystem/Tokens/Colors.swift"
    }
  }
}

private struct SpacingSection: View {
  private let items: [(String, CGFloat)] = [
    ("xxs", NessaSpacing.xxs),
    ("xs", NessaSpacing.xs),
    ("sm", NessaSpacing.sm),
    ("md", NessaSpacing.md),
    ("pageMargin", NessaSpacing.pageMargin),
    ("lg", NessaSpacing.lg),
    ("groupGap", NessaSpacing.groupGap),
    ("xl", NessaSpacing.xl),
    ("minTapTarget", NessaSpacing.minTapTarget),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      GallerySectionHeader(title: "Spacing")

      VStack(spacing: NessaSpacing.xs) {
        ForEach(items, id: \.0) { name, value in
          HStack(spacing: NessaSpacing.sm) {
            Text(name)
              .font(NessaType.mono)
              .foregroundStyle(NessaColor.ink)
              .frame(width: 112, alignment: .leading)

            RoundedRectangle(cornerRadius: NessaRadius.control / 2, style: .continuous)
              .fill(NessaColor.accent)
              .frame(width: value, height: 12)

            Spacer(minLength: 0)

            Text("\(formatPoints(value)) pt")
              .font(NessaType.mono)
              .foregroundStyle(NessaColor.quietInk)
          }
          .padding(NessaSpacing.sm)
          .background(
            NessaColor.surface,
            in: RoundedRectangle(cornerRadius: NessaRadius.row, style: .continuous)
          )
        }
      }
    }
  }
}

private struct RadiiSection: View {
  private let items: [(String, CGFloat)] = [
    ("control", NessaRadius.control),
    ("row", NessaRadius.row),
    ("answer", NessaRadius.answer),
    ("card", NessaRadius.card),
    ("questionCard", NessaRadius.questionCard),
    ("sheet", NessaRadius.sheet),
    ("pill", NessaRadius.pill),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      GallerySectionHeader(title: "Radii")

      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 130), spacing: NessaSpacing.sm)],
        spacing: NessaSpacing.sm
      ) {
        ForEach(items, id: \.0) { name, radius in
          VStack(spacing: NessaSpacing.xs) {
            RoundedRectangle(cornerRadius: min(radius, 32), style: .continuous)
              .fill(NessaColor.control)
              .overlay(
                RoundedRectangle(cornerRadius: min(radius, 32), style: .continuous)
                  .strokeBorder(NessaColor.hairline, lineWidth: 1)
              )
              .frame(height: 52)

            HStack {
              Text(name)
                .font(NessaType.mono)
                .foregroundStyle(NessaColor.ink)
              Spacer()
              Text(radius >= NessaRadius.pill ? "pill" : "\(formatPoints(radius))")
                .font(NessaType.mono)
                .foregroundStyle(NessaColor.quietInk)
            }
          }
          .padding(NessaSpacing.sm)
          .background(
            NessaColor.surface,
            in: RoundedRectangle(cornerRadius: NessaRadius.card, style: .continuous)
          )
        }
      }
    }
  }
}

private struct MetricsSection: View {
  private struct MetricRow: Identifiable {
    let label: String
    let phone: String
    let duo: String
    var id: String { label }
  }

  private let rows: [MetricRow] = {
    let p = NessaMetrics.phone
    let d = NessaMetrics.duo
    return [
      MetricRow(label: "textSize", phone: formatPoints(p.textSize), duo: formatPoints(d.textSize)),
      MetricRow(label: "secondLineSize", phone: formatPoints(p.secondLineSize), duo: formatPoints(d.secondLineSize)),
      MetricRow(label: "ageSize", phone: formatPoints(p.ageSize), duo: formatPoints(d.ageSize)),
      MetricRow(label: "tabTitle", phone: "\(formatPoints(p.tabTitleSize))/\(formatPoints(p.tabTitleLineHeight))", duo: "\(formatPoints(d.tabTitleSize))/\(formatPoints(d.tabTitleLineHeight))"),
      MetricRow(label: "pageTitle", phone: "\(formatPoints(p.pageTitleSize))/\(formatPoints(p.pageTitleLineHeight))", duo: "\(formatPoints(d.pageTitleSize))/\(formatPoints(d.pageTitleLineHeight))"),
      MetricRow(label: "question", phone: "\(formatPoints(p.questionSize))/\(formatPoints(p.questionLineHeight))", duo: "\(formatPoints(d.questionSize))/\(formatPoints(d.questionLineHeight))"),
      MetricRow(label: "pageMargin", phone: formatPoints(p.pageMargin), duo: formatPoints(d.pageMargin)),
      MetricRow(label: "detailMargin", phone: formatPoints(p.detailMargin), duo: formatPoints(d.detailMargin)),
      MetricRow(label: "groupGap", phone: formatPoints(p.groupGap), duo: formatPoints(d.groupGap)),
      MetricRow(label: "rowMinHeight", phone: formatPoints(p.rowMinHeight), duo: formatPoints(d.rowMinHeight)),
      MetricRow(label: "rowRadius", phone: formatPoints(p.rowRadius), duo: formatPoints(d.rowRadius)),
      MetricRow(label: "cardRadius", phone: formatPoints(p.cardRadius), duo: formatPoints(d.cardRadius)),
      MetricRow(label: "questionCardRadius", phone: formatPoints(p.questionCardRadius), duo: formatPoints(d.questionCardRadius)),
      MetricRow(label: "answerMinHeight", phone: formatPoints(p.answerMinHeight), duo: formatPoints(d.answerMinHeight)),
      MetricRow(label: "answerRadius", phone: formatPoints(p.answerRadius), duo: formatPoints(d.answerRadius)),
      MetricRow(label: "avatarSize", phone: formatPoints(p.avatarSize), duo: formatPoints(d.avatarSize)),
      MetricRow(label: "stackedAvatarSize", phone: formatPoints(p.stackedAvatarSize), duo: formatPoints(d.stackedAvatarSize)),
      MetricRow(label: "roundButtonSize", phone: formatPoints(p.roundButtonSize), duo: formatPoints(d.roundButtonSize)),
      MetricRow(label: "mainButtonHeight", phone: formatPoints(p.mainButtonHeight), duo: formatPoints(d.mainButtonHeight)),
      MetricRow(label: "messageBoxMinHeight", phone: formatPoints(p.messageBoxMinHeight), duo: formatPoints(d.messageBoxMinHeight)),
      MetricRow(label: "segmentHeight", phone: formatPoints(p.segmentHeight), duo: formatPoints(d.segmentHeight)),
      MetricRow(label: "projectTabHeight", phone: formatPoints(p.projectTabHeight), duo: formatPoints(d.projectTabHeight)),
      MetricRow(label: "projectTabStripHeight", phone: formatPoints(p.projectTabStripHeight), duo: formatPoints(d.projectTabStripHeight)),
      MetricRow(label: "sideIconSize", phone: formatPoints(p.sideIconSize), duo: formatPoints(d.sideIconSize)),
      MetricRow(label: "bottomBarHeight", phone: formatPoints(p.bottomBarHeight), duo: formatPoints(d.bottomBarHeight)),
      MetricRow(label: "newButtonSize", phone: formatPoints(p.newButtonSize), duo: formatPoints(d.newButtonSize)),
      MetricRow(label: "sheetRadius", phone: formatPoints(p.sheetRadius), duo: formatPoints(d.sheetRadius)),
      MetricRow(label: "minTapTarget", phone: formatPoints(p.minTapTarget), duo: formatPoints(d.minTapTarget)),
    ]
  }()

  var body: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      GallerySectionHeader(title: "Metrics")

      VStack(spacing: 0) {
        HStack {
          Text("Token")
            .font(NessaType.mono)
            .foregroundStyle(NessaColor.quietInk)
          Spacer()
          Text("Phone")
            .font(NessaType.mono)
            .foregroundStyle(NessaColor.quietInk)
            .frame(width: 64, alignment: .trailing)
          Text("Duo")
            .font(NessaType.mono)
            .foregroundStyle(NessaColor.quietInk)
            .frame(width: 64, alignment: .trailing)
        }
        .padding(.horizontal, NessaSpacing.sm)
        .padding(.vertical, NessaSpacing.xs)

        ForEach(rows) { row in
          Rectangle()
            .fill(NessaColor.hairline)
            .frame(height: 1)

          HStack {
            Text(row.label)
              .font(NessaType.mono)
              .foregroundStyle(NessaColor.ink)
            Spacer()
            Text(row.phone)
              .font(NessaType.mono)
              .foregroundStyle(NessaColor.quietInk)
              .frame(width: 64, alignment: .trailing)
            Text(row.duo)
              .font(NessaType.mono)
              .foregroundStyle(NessaColor.quietInk)
              .frame(width: 64, alignment: .trailing)
          }
          .padding(.horizontal, NessaSpacing.sm)
          .padding(.vertical, NessaSpacing.xs)
        }
      }
      .background(
        NessaColor.surface,
        in: RoundedRectangle(cornerRadius: NessaRadius.card, style: .continuous)
      )
    }
  }
}

private func formatPoints(_ value: CGFloat) -> String {
  let tenths = Int((value * 10).rounded())
  if tenths % 10 == 0 {
    return "\(tenths / 10)"
  }
  return "\(tenths / 10).\(abs(tenths % 10))"
}

// MARK: - Previews

#Preview("Tokens — Dark (Phone)") {
  NavigationStack {
    TokensGalleryView(initialMetrics: .phone)
  }
  .preferredColorScheme(.dark)
}

#Preview("Tokens — Light (Phone)") {
  NavigationStack {
    TokensGalleryView(initialMetrics: .phone)
  }
  .preferredColorScheme(.light)
}

#Preview("Tokens — Dark (Duo)") {
  NavigationStack {
    TokensGalleryView(initialMetrics: .duo)
  }
  .preferredColorScheme(.dark)
}

#Preview("Tokens — Light (Duo)") {
  NavigationStack {
    TokensGalleryView(initialMetrics: .duo)
  }
  .preferredColorScheme(.light)
}

#Preview("Tokens — Accessibility XXL") {
  NavigationStack {
    TokensGalleryView(initialMetrics: .phone)
  }
  .environment(\.dynamicTypeSize, .accessibility3)
  .preferredColorScheme(.dark)
}
#endif
