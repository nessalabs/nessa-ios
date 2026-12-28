import Charts
import NessaDesignSystem
import SwiftUI

/// A dashboard's file, read and worked out.
struct DashboardReading: Sendable {
  let dashboard: Dashboard
  let results: DashboardResults
  let summary: String?
  init(_ data: Data) throws {
    dashboard = try Dashboard.read(data)
    results = DashboardResults(dashboard)
    summary = dashboard.summary(in: results)
  }
}

/// A dashboard on a phone: its blocks under each other, straight on the ground.
struct DashboardView: View {
  let reading: DashboardReading
  @State private var width: CGFloat = 0

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: DashboardStyle.blockGap) {
        if let summary = reading.summary {
          Text(summary)
            .font(DashboardStyle.summary)
            .foregroundStyle(WorkStyle.quietInk)
            .fixedSize(horizontal: false, vertical: true)
        }
        ForEach(reading.dashboard.blocks.indices, id: \.self) { index in
          DashboardBlock(
            block: reading.dashboard.blocks[index], reading: reading,
            beside: width >= DashboardStyle.splitWidth)
        }
      }
      .padding(.horizontal, WorkStyle.horizontal)
      .padding(.top, NessaSpacing.xs)
      .padding(.bottom, NessaSpacing.xl)
    }
    .messagesScrollEdges()
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
  }
}

private struct DashboardBlock: View {
  let block: Dashboard.Block
  let reading: DashboardReading
  let beside: Bool

  var body: some View {
    switch block {
    case .stats(let items): DashboardNumbers(items: items, reading: reading)
    case .split(let blocks):
      let layout =
        beside
        ? AnyLayout(HStackLayout(alignment: .top, spacing: DashboardStyle.columnGap))
        : AnyLayout(VStackLayout(alignment: .leading, spacing: DashboardStyle.blockGap))
      layout {
        ForEach(blocks.indices, id: \.self) { index in
          // A block names a whole layout, so this can't go round forever.
          AnyView(DashboardBlock(block: blocks[index], reading: reading, beside: false))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
    case .donut(let title, let metrics, let center):
      DashboardDonut(title: title, metrics: metrics, center: center, reading: reading)
    case .trend(let id):
      DashboardPart(id: id, reading: reading) { DashboardTrend(name: $0.label, weeks: $1.parts) }
    case .bars(let id):
      DashboardPart(id: id, reading: reading) { DashboardBars(value: $1) }
    case .table(let id):
      DashboardPart(id: id, reading: reading) { metric, value in
        if case .rows(let rows) = value {
          DashboardRows(
            rows: rows,
            source: reading.dashboard.sources.first { $0.id == metric.source }?.rows ?? [])
        }
      }
    }
  }
}

/// A block of one metric under its name, or why the metric can't be worked out.
private struct DashboardPart<Content: View>: View {
  let id: String
  let reading: DashboardReading
  @ViewBuilder let content: (Dashboard.Metric, DashboardResults.Value) -> Content

  var body: some View {
    if let metric = reading.dashboard.metric(id), let value = reading.results[id] {
      VStack(alignment: .leading, spacing: DashboardStyle.partGap) {
        DashboardHeading(
          metric.label, count: { if case .rows(let rows) = value { rows.count } else { nil } }())
        if case .problem(let reason) = value {
          Text(reason).font(DashboardStyle.row).foregroundStyle(WorkStyle.quietInk)
        } else {
          content(metric, value)
        }
      }
    }
  }
}

private struct DashboardHeading: View {
  let title: String
  let count: Int?
  init(_ title: String, count: Int? = nil) {
    self.title = title
    self.count = count
  }
  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      Text(title).font(DashboardStyle.heading).foregroundStyle(WorkStyle.ink)
      Spacer(minLength: NessaSpacing.xs)
      if let count {
        Text(count, format: .number)
          .font(DashboardStyle.rowNumber).foregroundStyle(WorkStyle.quietInk)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }
}

private struct DashboardNumbers: View {
  let items: [Dashboard.Stat]
  let reading: DashboardReading
  @Environment(\.dynamicTypeSize) private var textSize

  var body: some View {
    LazyVGrid(
      columns: [
        GridItem(
          .adaptive(
            minimum: textSize.isAccessibilitySize
              ? DashboardStyle.largeNumberWidth : DashboardStyle.numberWidth),
          spacing: DashboardStyle.columnGap, alignment: .topLeading)
      ], alignment: .leading, spacing: DashboardStyle.columnGap
    ) {
      ForEach(items.indices, id: \.self) { index in number(items[index]) }
    }
  }

  private func number(_ item: Dashboard.Stat) -> some View {
    let metric = reading.dashboard.metric(item.metric)
    let value = reading.dashboard.words(item.metric, in: reading.results)
    let whole = item.of.map { reading.dashboard.words($0, in: reading.results) }
    return VStack(alignment: .leading, spacing: 2) {
      HStack(alignment: .firstTextBaseline, spacing: NessaSpacing.xxs) {
        Text(value).font(DashboardStyle.number).foregroundStyle(WorkStyle.ink)
        if let whole {
          Text("of \(whole)").font(DashboardStyle.whole).foregroundStyle(WorkStyle.quietInk)
        }
      }
      .lineLimit(1)
      .minimumScaleFactor(0.6)
      Text(metric?.label ?? "").font(DashboardStyle.caption).foregroundStyle(WorkStyle.quietInk)
        .lineLimit(2)
      if item.meter, let share = reading.results[item.metric]?.headline {
        DashboardMeter(share).padding(.top, NessaSpacing.xxs)
      }
    }
    .accessibilityElement(children: .combine)
  }
}

private struct DashboardDonut: View {
  let title: String
  let metrics: [String]
  let center: String?
  let reading: DashboardReading

  private struct Share: Identifiable {
    let id: String
    let name: String
    let words: String
    let value: Double
    let ink: Color
  }
  private var shares: [Share] {
    metrics.enumerated().compactMap { index, id in
      reading.dashboard.metric(id).map { metric in
        Share(
          id: id, name: metric.label, words: reading.dashboard.words(id, in: reading.results),
          value: max(reading.results[id]?.headline ?? 0, 0), ink: DashboardStyle.ink(index))
      }
    }
  }

  var body: some View {
    let shares = shares
    VStack(alignment: .leading, spacing: DashboardStyle.partGap) {
      DashboardHeading(title)
      ViewThatFits(in: .horizontal) {
        HStack(spacing: DashboardStyle.columnGap) {
          ring(shares)
          names(shares).frame(minWidth: DashboardStyle.numberWidth)
        }
        VStack(alignment: .leading, spacing: DashboardStyle.partGap) {
          ring(shares).frame(maxWidth: .infinity)
          names(shares)
        }
      }
    }
  }

  private func ring(_ shares: [Share]) -> some View {
    Chart(shares) { share in
      SectorMark(
        angle: .value(share.name, share.value), innerRadius: .ratio(DashboardStyle.donutHole),
        angularInset: 1
      )
      .cornerRadius(DashboardStyle.barRadius)
      .foregroundStyle(share.ink)
    }
    .chartLegend(.hidden)
    .overlay {
      if let center, let metric = reading.dashboard.metric(center) {
        VStack(spacing: 0) {
          Text(reading.dashboard.words(center, in: reading.results))
            .font(DashboardStyle.number).foregroundStyle(WorkStyle.ink)
          Text(metric.label).font(DashboardStyle.caption).foregroundStyle(WorkStyle.quietInk)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .padding(.horizontal, NessaSpacing.lg)
      }
    }
    .frame(width: DashboardStyle.donut, height: DashboardStyle.donut)
    // The names beside it say the same.
    .accessibilityHidden(true)
  }

  private func names(_ shares: [Share]) -> some View {
    VStack(spacing: 0) {
      ForEach(shares) { share in
        HStack(spacing: NessaSpacing.xs) {
          DashboardSwatch(share.ink)
          Text(share.name).font(DashboardStyle.row).foregroundStyle(WorkStyle.quietInk)
          Spacer(minLength: NessaSpacing.xs)
          Text(share.words).font(DashboardStyle.rowNumber).foregroundStyle(WorkStyle.ink)
        }
        .padding(.vertical, NessaSpacing.xxs + 2)
        .accessibilityElement(children: .combine)
      }
    }
  }
}

/// Weeks as bars. Holding a finger on them tells one week's number.
private struct DashboardTrend: View {
  let name: String
  let weeks: [DashboardResults.Part]
  @State private var held: Int?

  private var shown: Int? {
    guard !weeks.isEmpty else { return nil }
    return held.map { min(max($0, 0), weeks.count - 1) }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: DashboardStyle.partGap) {
      Chart(weeks.indices, id: \.self) { index in
        BarMark(
          x: .value("Week", index), y: .value(name, weeks[index].value), width: .ratio(0.66)
        )
        .cornerRadius(DashboardStyle.barRadius)
        .foregroundStyle(
          shown == nil || shown == index ? DashboardStyle.inks[0] : DashboardStyle.restInk
        )
        .accessibilityLabel("Week of \(DashboardCopy.day(weeks[index].key))")
        .accessibilityValue(weeks[index].value.formatted())
      }
      .chartXScale(domain: -0.5...(Double(max(weeks.count, 1)) - 0.5))
      .chartXAxis(.hidden)
      .chartYAxis(.hidden)
      .chartXSelection(value: $held)
      .frame(height: DashboardStyle.chart)
      HStack {
        if let shown {
          Text("Week of \(DashboardCopy.day(weeks[shown].key))")
          Spacer(minLength: NessaSpacing.xs)
          Text(weeks[shown].value, format: .number)
            .font(DashboardStyle.rowNumber).foregroundStyle(WorkStyle.ink)
        } else {
          Text(weeks.first.map { DashboardCopy.day($0.key) } ?? "")
          Spacer(minLength: NessaSpacing.xs)
          Text(weeks.count > 1 ? weeks.last.map { DashboardCopy.day($0.key) } ?? "" : "")
        }
      }
      .font(DashboardStyle.caption)
      .foregroundStyle(WorkStyle.quietInk)
      .accessibilityHidden(true)
    }
    .sensoryFeedback(.selection, trigger: shown)
  }
}

private struct DashboardBars: View {
  let value: DashboardResults.Value

  var body: some View {
    let parts = value.parts
    let most = Double(max(parts.map(\.value).max() ?? 1, 1))
    let dated = if case .weeks = value { true } else { false }
    LazyVStack(spacing: DashboardStyle.partGap) {
      ForEach(parts) { part in
        VStack(spacing: NessaSpacing.xxs + 2) {
          HStack(alignment: .firstTextBaseline) {
            Text(dated ? DashboardCopy.day(part.key) : part.key)
              .font(DashboardStyle.row).foregroundStyle(WorkStyle.ink)
            Spacer(minLength: NessaSpacing.xs)
            Text(part.value, format: .number)
              .font(DashboardStyle.rowNumber).foregroundStyle(WorkStyle.quietInk)
          }
          DashboardMeter(Double(part.value) / most)
        }
        .accessibilityElement(children: .combine)
      }
    }
  }
}

private struct DashboardRows: View {
  let rows: [Int]
  let source: [Dashboard.Row]
  @State private var all = false
  private static let first = 6

  var body: some View {
    LazyVStack(alignment: .leading, spacing: 0) {
      ForEach(all ? rows : Array(rows.prefix(Self.first)), id: \.self) { index in
        let line = DashboardRowLine(source[index], at: index)
        HStack(alignment: .firstTextBaseline, spacing: NessaSpacing.sm) {
          VStack(alignment: .leading, spacing: 1) {
            Text(line.text).font(DashboardStyle.row).foregroundStyle(WorkStyle.ink).lineLimit(2)
            if !line.tags.isEmpty {
              Text(line.tags.joined(separator: ", "))
                .font(DashboardStyle.caption).foregroundStyle(WorkStyle.quietInk).lineLimit(1)
            }
          }
          Spacer(minLength: 0)
          Text(line.id).font(DashboardStyle.caption.monospacedDigit())
            .foregroundStyle(WorkStyle.faintInk)
        }
        .padding(.vertical, NessaSpacing.xs)
        .frame(minHeight: DashboardStyle.rowHeight)
        .accessibilityElement(children: .combine)
      }
      if !all, rows.count > Self.first {
        Button("Show all \(rows.count.formatted())") { all = true }
          .font(DashboardStyle.row)
          .foregroundStyle(WorkStyle.quietInk)
          .buttonStyle(.nessaPress)
          .frame(minHeight: DashboardStyle.rowHeight)
      }
    }
  }
}

enum DashboardCopy {
  /// A day of the file, "Dec 21": the day it names, whatever the phone's time zone.
  static func day(_ key: String) -> String {
    guard let day = CalendarDay(key) else { return key }
    let utc = TimeZone(secondsFromGMT: 0) ?? .gmt
    return Date(timeIntervalSince1970: Double(day.number) * 86_400).formatted(
      Date.FormatStyle(timeZone: utc).month(.abbreviated).day())
  }
}
