import Foundation

/// The computer's pages as the browser page lists them: the open ones, then visits by day.
public struct BrowserPages: Equatable, Sendable {
  public enum Day: Hashable, Sendable {
    case today, yesterday
    case earlier(Date)
  }
  public struct Visits: Equatable, Identifiable, Sendable {
    public let day: Day
    public let pages: [BrowserPageEntry]
    public var id: Day { day }
  }
  public let open: [BrowserPageEntry]
  public let visits: [Visits]
  public var isEmpty: Bool { open.isEmpty && visits.isEmpty }

  /// `words` leaves only pages whose title or address has every one of them.
  public init(
    _ pages: [BrowserPageEntry], matching words: String = "", now: Date = .now,
    calendar: Calendar = .current
  ) {
    let words = words.split(whereSeparator: \.isWhitespace)
    let found = pages.filter { page in
      words.allSatisfy {
        page.title.localizedCaseInsensitiveContains($0)
          || page.address.localizedCaseInsensitiveContains($0)
      }
    }
    open = found.filter(\.open)
    let today = calendar.startOfDay(for: now)
    let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
    var visits: [Visits] = []
    for page in found.filter({ !$0.open }).sorted(by: { $0.visitedAtMs > $1.visitedAtMs }) {
      let start = calendar.startOfDay(for: Date(timeIntervalSince1970: page.visitedAtMs / 1000))
      let day: Day = start >= today ? .today : start == yesterday ? .yesterday : .earlier(start)
      if visits.last?.day == day, let last = visits.popLast() {
        visits.append(Visits(day: day, pages: last.pages + [page]))
      } else {
        visits.append(Visits(day: day, pages: [page]))
      }
    }
    self.visits = visits
  }
}

/// The letter that stands for a site in a list, and which of a few colors it has. A site always
/// gets the same one.
public struct SiteMark: Equatable, Sendable {
  public let letter: String
  /// Nil for a page of the computer's own, which has no color.
  public let color: Int?

  public init(title: String, address: String, colors: Int) {
    let url = URL(string: address)
    let local = url.flatMap(LocalPageAddress.init) != nil
    let name = Self.name(of: url?.host ?? "")
    let source = local || name.isEmpty ? title : name
    letter = source.first { $0.isLetter || $0.isNumber }.map { $0.uppercased() } ?? "•"
    color =
      local || name.isEmpty || colors < 1
      ? nil : name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % colors
  }

  /// The part of a host people call the site by: "mozilla" of developer.mozilla.org.
  private static func name(of host: String) -> String {
    var labels = host.lowercased().split(separator: ".").map(String.init)
    if labels.count > 1 { labels.removeLast() }
    if labels.count > 1, let last = labels.last, last.count <= 3, last != "www",
      labels[labels.count - 2] != "www"
    {
      labels.removeLast()
    }
    return labels.last ?? ""
  }
}
