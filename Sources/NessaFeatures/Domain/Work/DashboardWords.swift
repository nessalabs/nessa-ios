import Foundation

extension Dashboard.Metric.Format {
  /// A worked-out number as the desktop writes it, whatever language the phone is in: the words
  /// around it come from the file.
  func words(_ value: Double?) -> String {
    guard let value else { return "–" }
    switch self {
    case .percent: return "\(Self.figures(value * 100, digits: 0))%"
    case .days:
      let days = Self.figures(value, digits: 1)
      return days == "1" ? "1 day" : "\(days) days"
    case .number: return Self.figures(value, digits: 1)
    }
  }
  private static func figures(_ value: Double, digits: Int) -> String {
    value.formatted(
      .number.precision(.fractionLength(0...digits)).rounded(rule: .toNearestOrAwayFromZero)
        .locale(Locale(identifier: "en_US")))
  }
}

extension Dashboard {
  func metric(_ id: String) -> Metric? { metrics.first { $0.id == id } }

  /// The metric's number in words, or the reason there is none.
  func words(_ id: String, in results: DashboardResults) -> String {
    guard let metric = metric(id), let value = results[id] else { return "–" }
    return metric.format.words(value.headline)
  }

  /// The summary with every `{metric}` in it replaced by that metric's number.
  func summary(in results: DashboardResults) -> String? {
    summary.map { text in
      text.replacing(#/\{([A-Za-z0-9_-]+)\}/#) { match in
        metric(String(match.1)) == nil ? String(match.0) : words(String(match.1), in: results)
      }
    }
  }
}

/// One of a source's rows on one line, by the desktop's rule.
struct DashboardRowLine: Equatable, Sendable {
  let id: String
  let text: String
  let tags: [String]

  init(_ row: Dashboard.Row, at index: Int) {
    id = row["number"]?.words ?? row["id"]?.words ?? String(index + 1)
    text =
      row["title"]?.words ?? row["name"]?.words
      // A row keeps no order of its own, so its fields go by name.
      ?? row.sorted { $0.key < $1.key }
      .map { field, cell in "\(field): \(cell.words ?? "–")" }.joined(separator: " · ")
    if case .list(let labels) = row["labels"] { tags = labels } else { tags = [] }
  }
}
