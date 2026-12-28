import Foundation

/// A dashboard's metrics worked out from its rows, by the desktop's rules, so both show the same
/// numbers. O(metrics × rows), once per file.
struct DashboardResults: Sendable, Equatable {
  struct Part: Sendable, Equatable, Identifiable {
    /// A group's name, or a week's Monday as `2026-12-28`.
    let key: String
    let value: Int
    var id: String { key }
  }
  enum Value: Sendable, Equatable {
    /// `nil` where nothing can be divided, or no row has the dates.
    case number(Double?)
    case groups([Part])
    case weeks([Part])
    /// Which of the source's rows, in the file's order.
    case rows([Int])
    /// Why it can't be worked out.
    case problem(String)

    var headline: Double? {
      switch self {
      case .number(let value): value
      case .rows(let rows): Double(rows.count)
      default: nil
      }
    }
    var rows: [Int]? {
      if case .rows(let rows) = self { return rows }
      return nil
    }
    var parts: [Part] {
      switch self {
      case .groups(let parts), .weeks(let parts): parts
      default: []
      }
    }
  }

  let values: [String: Value]
  subscript(_ id: String) -> Value? { values[id] }

  init(_ dashboard: Dashboard) {
    let sources = Dictionary(
      dashboard.sources.map { ($0.id, $0.rows) }, uniquingKeysWith: { first, _ in first })
    var values: [String: Value] = [:]
    var heights: [String: Int] = [:]
    // Each round works out the metrics whose inputs are known. What is left when a round finds
    // none goes round in a circle.
    var waiting = dashboard.metrics
    while !waiting.isEmpty {
      let ready = waiting.filter { $0.formula.inputs.allSatisfy { values[$0] != nil } }
      guard !ready.isEmpty else { break }
      for metric in ready {
        let height = metric.formula.inputs.map { (heights[$0] ?? 0) + 1 }.max() ?? 0
        heights[metric.id] = height
        values[metric.id] =
          height > Dashboard.Limit.depth
          ? .problem("Worked out through more than \(Dashboard.Limit.depth) other metrics")
          : Self.value(of: metric, in: sources[metric.source] ?? [], given: values)
      }
      let known = Set(ready.map(\.id))
      waiting.removeAll { known.contains($0.id) }
    }
    for metric in waiting { values[metric.id] = .problem("Worked out from itself") }
    self.values = values
  }

  private static func value(
    of metric: Dashboard.Metric, in rows: [Dashboard.Row], given values: [String: Value]
  ) -> Value {
    switch metric.formula {
    case .count(let filter): return .number(Double(kept(rows, filter).count))
    case .rows(let filter): return .rows(kept(rows, filter))
    case .ratio(let of, let to):
      for id in [of, to] {
        if case .problem = values[id] { return .problem("\(id) can’t be worked out") }
      }
      guard let top = values[of]?.headline, let bottom = values[to]?.headline, bottom != 0,
        abs(top / bottom) < Dashboard.Limit.largest
      else { return .number(nil) }
      return .number(top / bottom)
    case .medianDays(let from, let until, let filter):
      let days = kept(rows, filter).compactMap { index -> Int? in
        guard let start = CalendarDay(rows[index][from]), let end = CalendarDay(rows[index][until])
        else { return nil }
        return end.number - start.number
      }.sorted()
      guard !days.isEmpty else { return .number(nil) }
      let middle = days.count / 2
      return .number(
        days.count.isMultiple(of: 2)
          ? Double(days[middle - 1] + days[middle]) / 2 : Double(days[middle]))
    case .countBy(let field, let top, let filter):
      let counted = counts(kept(rows, filter).flatMap { keys(rows[$0][field]) })
      let parts = counted.map { Part(key: $0.key, value: $0.value) }.sorted { (a: Part, b: Part) in
        a.value == b.value
          ? a.key.localizedCompare(b.key) == .orderedAscending : a.value > b.value
      }
      if let top { return .groups(Array(parts.prefix(top))) }
      return parts.count > Dashboard.Limit.parts
        ? .problem("Has more groups than a chart can show") : .groups(parts)
    case .perWeek(let field, let filter):
      let counted = counts(
        kept(rows, filter).compactMap { CalendarDay(rows[$0][field])?.monday.number })
      guard let first = counted.keys.min(), let last = counted.keys.max() else {
        return .problem("No row has a \(field) date")
      }
      guard (last - first) / 7 < Dashboard.Limit.parts else {
        return .problem("Spans more weeks than a chart can show")
      }
      return .weeks(
        stride(from: first, through: last, by: 7).map {
          Part(key: CalendarDay(number: $0).text, value: counted[$0] ?? 0)
        })
    }
  }

  private static func counts<Key: Hashable>(_ keys: [Key]) -> [Key: Int] {
    keys.reduce(into: [:]) { $0[$1, default: 0] += 1 }
  }
  private static func keys(_ cell: Dashboard.Cell?) -> [String] {
    if case .list(let items) = cell { return Array(Set(items)) }
    return cell?.words.map { [$0] } ?? []
  }

  private static func kept(_ rows: [Dashboard.Row], _ filter: Dashboard.Where) -> [Int] {
    rows.indices.filter { index in
      filter.allSatisfy { field, match in matches(rows[index][field] ?? .none, match) }
    }
  }
  private static func matches(_ cell: Dashboard.Cell, _ match: Dashboard.Match) -> Bool {
    switch match {
    case .any(let wanted): return wanted.contains { holds(cell, $0) }
    case .not(let unwanted): return !holds(cell, unwanted)
    case .contains(let words):
      if case .list(let items) = cell {
        return items.contains { $0.range(of: words, options: .caseInsensitive) != nil }
      }
      return cell.words?.range(of: words, options: .caseInsensitive) != nil
    }
  }
  /// A list holds a value when one of its items is it.
  private static func holds(_ cell: Dashboard.Cell, _ wanted: Dashboard.Cell) -> Bool {
    if case .list(let items) = cell, case .text(let text) = wanted { return items.contains(text) }
    return cell == wanted
  }
}

/// A day of the calendar counted from 1 January 1970, with no clock or time zone in it.
struct CalendarDay: Equatable, Sendable {
  let number: Int
  init(number: Int) { self.number = number }

  /// A cell that starts with a real date, `2026-12-28`.
  init?(_ cell: Dashboard.Cell?) {
    guard case .text(let text) = cell else { return nil }
    self.init(text)
  }
  init?(_ text: String) {
    let bytes = Array(text.utf8.prefix(10))
    guard bytes.count == 10, bytes[4] == 45, bytes[7] == 45 else { return nil }
    func digits(_ range: Range<Int>) -> Int? {
      bytes[range].reduce(Int?(0)) { sum, byte in
        guard let sum, (48...57).contains(byte) else { return nil }
        return sum * 10 + Int(byte - 48)
      }
    }
    guard let year = digits(0..<4), let month = digits(5..<7), let day = digits(8..<10),
      (1...12).contains(month), (1...31).contains(day)
    else { return nil }
    // Years counted from March, so the leap day is the last of its year.
    let shifted = month <= 2 ? year - 1 : year
    let era = (shifted >= 0 ? shifted : shifted - 399) / 400
    let ofEra = shifted - era * 400
    let ofYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
    number = era * 146_097 + ofEra * 365 + ofEra / 4 - ofEra / 100 + ofYear - 719_468
    // 31 February would name a day in March.
    guard self.text == String(text.prefix(10)) else { return nil }
  }

  var monday: CalendarDay { CalendarDay(number: number - ((number + 3) % 7 + 7) % 7) }

  var date: (year: Int, month: Int, day: Int) {
    let days = number + 719_468
    let era = (days >= 0 ? days : days - 146_096) / 146_097
    let ofEra = days - era * 146_097
    let yearOfEra = (ofEra - ofEra / 1460 + ofEra / 36_524 - ofEra / 146_096) / 365
    let ofYear = ofEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
    let shifted = (5 * ofYear + 2) / 153
    let month = shifted < 10 ? shifted + 3 : shifted - 9
    return (
      yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, ofYear - (153 * shifted + 2) / 5 + 1
    )
  }
  var text: String {
    let (year, month, day) = date
    func padded(_ value: Int, _ width: Int) -> String {
      let digits = String(value)
      return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }
    return "\(padded(year, 4))-\(padded(month, 2))-\(padded(day, 2))"
  }
}
