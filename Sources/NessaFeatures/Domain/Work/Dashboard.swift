import Foundation

/// A dashboard artifact (`nessa.dashboard/1`): rows, metrics worked out from them, and the blocks
/// that show the metrics. The file holds no finished number, so each one is worked out here.
struct Dashboard: Sendable, Equatable {
  static let format = "nessa.dashboard/1"
  /// The bounds the desktop reads a dashboard within, so both show the same one.
  enum Limit {
    static let parts = 1_000
    static let depth = 32
    static let nesting = 32
    static let largest = 1e13
  }

  enum Cell: Sendable, Hashable {
    case text(String), number(Double), flag(Bool), list([String]), none
  }
  typealias Row = [String: Cell]

  struct Source: Sendable, Equatable {
    let id: String
    let name: String
    let rows: [Row]
  }

  enum Match: Sendable, Equatable {
    case any([Cell])
    case not(Cell)
    case contains(String)
  }
  typealias Where = [String: Match]

  enum Formula: Sendable, Equatable {
    case count(Where)
    case ratio(of: String, to: String)
    case medianDays(from: String, until: String, Where)
    case countBy(field: String, top: Int?, Where)
    case perWeek(field: String, Where)
    case rows(Where)

    enum Gives { case number, groups, weeks, rows }
    var gives: Gives {
      switch self {
      case .count, .ratio, .medianDays: .number
      case .countBy: .groups
      case .perWeek: .weeks
      case .rows: .rows
      }
    }
    var inputs: [String] {
      if case .ratio(let of, let to) = self { return [of, to] }
      return []
    }
  }

  struct Metric: Sendable, Equatable {
    enum Format: String, Sendable, Decodable { case number, percent, days }
    let id: String
    let label: String
    let source: String
    let formula: Formula
    let format: Format
  }

  struct Stat: Sendable, Equatable {
    let metric: String
    let of: String?
    let meter: Bool
    let trend: String?
  }

  indirect enum Block: Sendable, Equatable {
    case stats([Stat])
    case split([Block])
    case donut(title: String, metrics: [String], center: String?)
    case trend(String)
    case bars(String)
    case table(String)
  }

  let title: String
  let summary: String?
  let sources: [Source]
  let metrics: [Metric]
  let blocks: [Block]
}

// MARK: - Reading the file

extension Dashboard: Decodable {
  /// Reads and checks a whole file. O(size of the file).
  static func read(_ data: Data) throws -> Dashboard {
    let dashboard = try JSONDecoder().decode(Dashboard.self, from: data)
    guard dashboard.holdsTogether else { throw DashboardError.unreadable }
    return dashboard
  }

  private enum Keys: String, CodingKey { case format, title, summary, sources, metrics, blocks }
  init(from decoder: any Decoder) throws {
    let file = try decoder.container(keyedBy: Keys.self)
    guard try file.decode(String.self, forKey: .format) == Self.format else {
      throw DashboardError.unreadable
    }
    title = try file.decode(String.self, forKey: .title)
    summary = try file.decodeIfPresent(String.self, forKey: .summary)
    sources = try file.decode([Source].self, forKey: .sources)
    metrics = try file.decode([Metric].self, forKey: .metrics)
    blocks = try file.decode([Block].self, forKey: .blocks)
  }

  /// Every name leads to something that fits where it is used.
  private var holdsTogether: Bool {
    let sources = Set(sources.map(\.id))
    let metrics = Dictionary(metrics.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    guard sources.count == self.sources.count, metrics.count == self.metrics.count else {
      return false
    }
    func gives(_ id: String, _ taken: [Formula.Gives]) -> Bool {
      metrics[id].map { taken.contains($0.formula.gives) } ?? false
    }
    for metric in self.metrics {
      guard sources.contains(metric.source),
        metric.format == .number || metric.formula.gives == .number,
        metric.formula.inputs.allSatisfy({
          gives($0, [.number, .rows]) && metrics[$0]?.source == metric.source
        })
      else { return false }
    }
    func fits(_ block: Block) -> Bool {
      switch block {
      case .stats(let items):
        items.allSatisfy { item in
          metrics[item.metric] != nil
            && (!item.meter || metrics[item.metric]?.format == .percent)
            && (item.of.map { gives($0, [.number, .rows]) } ?? true)
            && (item.trend.map { gives($0, [.weeks]) } ?? true)
        }
      case .split(let blocks): blocks.allSatisfy(fits)
      case .donut(_, let shown, let center):
        (shown + (center.map { [$0] } ?? [])).allSatisfy { gives($0, [.number, .rows]) }
      case .trend(let id): gives(id, [.weeks])
      case .bars(let id): gives(id, [.groups, .weeks])
      case .table(let id): gives(id, [.rows])
      }
    }
    return blocks.allSatisfy(fits)
  }
}

enum DashboardError: Error, Equatable { case unreadable }

extension Dashboard.Cell: Decodable {
  init(from decoder: any Decoder) throws {
    let value = try decoder.singleValueContainer()
    if value.decodeNil() {
      self = .none
    } else if let text = try? value.decode(String.self) {
      self = .text(text)
    } else if let flag = try? value.decode(Bool.self) {
      self = .flag(flag)
    } else if let number = try? value.decode(Double.self) {
      self = .number(number)
    } else {
      self = .list(try value.decode([String].self))
    }
  }

  /// The cell as words; `nil` for none.
  var words: String? {
    switch self {
    case .text(let text): text
    case .number(let number):
      number == number.rounded() && abs(number) < 1e15 ? String(Int64(number)) : String(number)
    case .flag(let flag): flag ? "true" : "false"
    case .list(let items): items.joined(separator: ", ")
    case .none: nil
    }
  }
}

extension Dashboard.Source: Decodable {
  private enum CodingKeys: String, CodingKey { case id, name, rows }
}

extension Dashboard.Match: Decodable {
  private enum Keys: String, CodingKey { case not, contains }
  init(from decoder: any Decoder) throws {
    if let rule = try? decoder.container(keyedBy: Keys.self) {
      if rule.contains(.not) {
        self = .not(try rule.decode(Dashboard.Cell.self, forKey: .not))
      } else {
        self = .contains(try rule.decode(String.self, forKey: .contains))
      }
      return
    }
    let value = try decoder.singleValueContainer()
    if let wanted = try? value.decode([Dashboard.Cell].self) {
      guard !wanted.isEmpty else { throw DashboardError.unreadable }
      self = .any(wanted)
    } else {
      self = .any([try value.decode(Dashboard.Cell.self)])
    }
  }
}

extension Dashboard.Formula: Decodable {
  private enum Keys: String, CodingKey, CaseIterable {
    case count, ratio, median, countBy, perWeek, rows
  }
  private struct Body: Decodable {
    var `where`: Dashboard.Where?
    var of: String?
    var to: String?
    var daysBetween: [String]?
    var field: String?
    var top: Int?
    func field(_ value: String?) throws -> String {
      guard let value, !value.isEmpty else { throw DashboardError.unreadable }
      return value
    }
  }
  init(from decoder: any Decoder) throws {
    let formula = try decoder.container(keyedBy: Keys.self)
    guard formula.allKeys.count == 1, let name = formula.allKeys.first else {
      throw DashboardError.unreadable
    }
    let body = try formula.decode(Body.self, forKey: name)
    let rows = body.where ?? [:]
    switch name {
    case .count: self = .count(rows)
    case .rows: self = .rows(rows)
    case .ratio: self = .ratio(of: try body.field(body.of), to: try body.field(body.to))
    case .perWeek: self = .perWeek(field: try body.field(body.field), rows)
    case .median:
      guard let days = body.daysBetween, days.count == 2 else { throw DashboardError.unreadable }
      self = .medianDays(from: days[0], until: days[1], rows)
    case .countBy:
      guard body.top.map({ (1...Dashboard.Limit.parts).contains($0) }) ?? true else {
        throw DashboardError.unreadable
      }
      self = .countBy(field: try body.field(body.field), top: body.top, rows)
    }
  }
}

extension Dashboard.Metric: Decodable {
  private enum Keys: String, CodingKey { case id, label, source, formula, format }
  init(from decoder: any Decoder) throws {
    let metric = try decoder.container(keyedBy: Keys.self)
    id = try metric.decode(String.self, forKey: .id)
    label = try metric.decode(String.self, forKey: .label)
    source = try metric.decode(String.self, forKey: .source)
    formula = try metric.decode(Dashboard.Formula.self, forKey: .formula)
    format = try metric.decodeIfPresent(Format.self, forKey: .format) ?? .number
  }
}

extension Dashboard.Stat: Decodable {
  private enum Keys: String, CodingKey { case metric, of, meter, trend }
  init(from decoder: any Decoder) throws {
    let stat = try decoder.container(keyedBy: Keys.self)
    metric = try stat.decode(String.self, forKey: .metric)
    of = try stat.decodeIfPresent(String.self, forKey: .of)
    meter = try stat.decodeIfPresent(Bool.self, forKey: .meter) ?? false
    trend = try stat.decodeIfPresent(String.self, forKey: .trend)
  }
}

extension Dashboard.Block: Decodable {
  private enum Keys: String, CodingKey { case kind, items, title, metrics, center, metric }
  private enum Kind: String, Decodable { case stats, split, donut, trend, bars, table }
  init(from decoder: any Decoder) throws {
    guard decoder.codingPath.count <= 2 * (Dashboard.Limit.nesting + 1) else {
      throw DashboardError.unreadable
    }
    let block = try decoder.container(keyedBy: Keys.self)
    switch try block.decode(Kind.self, forKey: .kind) {
    case .stats:
      let items = try block.decode([Dashboard.Stat].self, forKey: .items)
      guard items.count <= Dashboard.Limit.parts else { throw DashboardError.unreadable }
      self = .stats(items)
    case .split: self = .split(try block.decode([Dashboard.Block].self, forKey: .items))
    case .donut:
      let metrics = try block.decode([String].self, forKey: .metrics)
      guard metrics.count <= Dashboard.Limit.parts, Set(metrics).count == metrics.count else {
        throw DashboardError.unreadable
      }
      self = .donut(
        title: try block.decode(String.self, forKey: .title), metrics: metrics,
        center: try block.decodeIfPresent(String.self, forKey: .center))
    case .trend: self = .trend(try block.decode(String.self, forKey: .metric))
    case .bars: self = .bars(try block.decode(String.self, forKey: .metric))
    case .table: self = .table(try block.decode(String.self, forKey: .metric))
    }
  }
}
