import Foundation

/// What was typed into the browser's field, read as the computer's browser reads it.
public enum BrowserAddress {
  static let search = "https://www.google.com/search"
  private static let longestSearch = 2000

  /// Where `typed` leads: an address, or a search for the words. Nil where there is nothing to
  /// open.
  public static func url(for typed: String) -> URL? {
    let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    if text.contains(where: \.isWhitespace) { return searching(text) }
    if matches(text, #"^:\d{1,5}(?:[/?#]\S*)?$"#) { return web("http://localhost" + text) }
    if matches(text, #"^(?:localhost|127\.0\.0\.1|\[::1\])(?=[:/?#]|$)"#) {
      return web("http://" + text)
    }
    if matches(text, #"^[^/:?#@\s]+\.[^/:?#@\s]+:\d+(?=[/?#]|$)"#) { return web("https://" + text) }
    if matches(text, #"^[a-z][a-z\d+.-]*:"#) { return web(text) }
    if matches(text, #"^(?:[a-z\d](?:[a-z\d-]*[a-z\d])?\.)+[a-z]{2,}(?::\d+)?(?:[/?#]\S*)?$"#)
      || matches(text, #"^(?:\d{1,3}\.){3}\d{1,3}(?::\d+)?(?:[/?#]\S*)?$"#),
      let url = web("https://" + text)
    {
      return url
    }
    return searching(text)
  }

  /// An address as people read it: the site and what follows, without what every page has.
  public static func short(_ address: String) -> String {
    guard let parts = URLComponents(string: address), let host = parts.host, !host.isEmpty else {
      return address
    }
    let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    return parts.port.map { "\(site):\($0)" } ?? site
  }

  /// Whether `url` is a page a web view can load.
  public static func isWeb(_ url: URL) -> Bool {
    ["http", "https"].contains(url.scheme?.lowercased())
  }

  private static func searching(_ words: String) -> URL? {
    guard words.utf8.count <= longestSearch else { return nil }
    var parts = URLComponents(string: search)
    parts?.queryItems = [URLQueryItem(name: "q", value: words)]
    // A plus stays a plus: in a query it would be read as a space.
    let query = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    parts?.percentEncodedQuery = query
    return parts?.url
  }
  private static func web(_ text: String) -> URL? {
    guard let parts = URLComponents(string: text), let url = parts.url, isWeb(url),
      parts.host?.isEmpty == false, parts.user == nil, parts.password == nil
    else { return nil }
    return url
  }
  private static func matches(_ text: String, _ pattern: String) -> Bool {
    text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
  }
}

/// A page served by the computer itself, which only it can reach.
public struct LocalPageAddress: Equatable, Sendable {
  /// The host and port the page is asked for by, as its server expects them.
  public let authority: String
  public let port: Int
  /// The path, query and fragment, starting with "/".
  public let path: String

  public init?(_ url: URL) {
    guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
      let scheme = parts.scheme?.lowercased(), scheme == "http",
      let host = parts.host?.lowercased(),
      ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host) || host.hasSuffix(".localhost")
    else { return nil }
    port = parts.port ?? 80
    let name = host == "::1" ? "[::1]" : host
    authority = parts.port.map { "\(name):\($0)" } ?? name
    path =
      (parts.percentEncodedPath.isEmpty ? "/" : parts.percentEncodedPath)
      + (parts.percentEncodedQuery.map { "?\($0)" } ?? "")
      + (parts.percentEncodedFragment.map { "#\($0)" } ?? "")
  }
}

extension LocalPageAddress {
  /// Where this page is while `site` serves its server on the phone.
  func served(by site: any LocalPageSite) -> URL {
    guard let port = site.url.port, let url = URL(string: "http://localhost:\(port)\(path)") else {
      return site.url
    }
    return url
  }

  /// The address people know this page by, given the authority its server has on the computer.
  func known(as authority: String) -> URL? { URL(string: "http://\(authority)\(path)") }
}
