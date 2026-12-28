import Foundation

/// Where a site's icon may be found, best first: what its page names, then the two places a site
/// keeps one without saying so.
enum SiteIconLinks {
  static func candidates(in page: String, at site: URL) -> [URL] {
    let named = tags(in: page).compactMap { link(in: $0, at: site) }
    let ranked = named.enumerated().sorted {
      ($0.element.rank, -$0.offset) > ($1.element.rank, -$1.offset)
    }
    var seen: Set<URL> = []
    return (ranked.map(\.element.url)
      + ["/apple-touch-icon.png", "/favicon.ico"].compactMap { address($0, at: site) })
      .filter { seen.insert($0).inserted }
  }

  private static func tags(in page: String) -> [String] {
    var tags: [String] = []
    var rest = page[...]
    while let start = rest.range(of: "<link", options: .caseInsensitive),
      let end = rest[start.upperBound...].firstIndex(of: ">")
    {
      tags.append(String(rest[start.upperBound..<end]))
      rest = rest[end...]
    }
    return tags
  }

  /// An icon made for a phone's home screen is the sharpest; then a drawing, then the largest
  /// picture. A mask is one color, not the site's icon.
  private static func link(in tag: String, at site: URL) -> (url: URL, rank: Int)? {
    guard let rel = value("rel", in: tag)?.lowercased(), rel.contains("icon"),
      !rel.contains("mask"), let href = value("href", in: tag),
      let url = address(href.replacingOccurrences(of: "&amp;", with: "&"), at: site)
    else { return nil }
    if rel.contains("apple-touch-icon") { return (url, 2000) }
    if value("type", in: tag)?.contains("svg") == true || url.pathExtension.lowercased() == "svg" {
      return (url, 1000)
    }
    let side = value("sizes", in: tag).flatMap { Int($0.prefix(while: \.isNumber)) } ?? 0
    return (url, min(side, 999))
  }

  private static func address(_ text: String, at site: URL) -> URL? {
    guard let url = URL(string: text, relativeTo: site)?.absoluteURL, BrowserAddress.isWeb(url)
    else { return nil }
    return url
  }

  private static func value(_ name: String, in tag: String) -> String? {
    let pattern = #"(?:^|\s)\#(name)\s*=\s*("[^"]*"|'[^']*'|[^\s"'>]+)"#
    guard let found = tag.range(of: pattern, options: [.regularExpression, .caseInsensitive]),
      let equals = tag[found].firstIndex(of: "=")
    else { return nil }
    return tag[tag.index(after: equals)..<found.upperBound]
      .trimmingCharacters(in: CharacterSet(charactersIn: "\"' \n\t\r"))
  }
}
