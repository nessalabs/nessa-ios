import Foundation
import Testing

@testable import NessaFeatures

@Test(arguments: [
  ("example.com", "https://example.com"), ("docs.rs/serde?x=1", "https://docs.rs/serde?x=1"),
  ("app.local:3000", "https://app.local:3000"), ("localhost:3000", "http://localhost:3000"),
  ("localhost", "http://localhost"), (":5173/app", "http://localhost:5173/app"),
  ("127.0.0.1:3000", "http://127.0.0.1:3000"), ("10.0.0.2:8080", "https://10.0.0.2:8080"),
  ("http://app.local:3000", "http://app.local:3000"),
  ("browser tests", "https://www.google.com/search?q=browser%20tests"),
  ("  nessa ", "https://www.google.com/search?q=nessa"),
  ("v1.2", "https://www.google.com/search?q=v1.2"),
  ("2+2", "https://www.google.com/search?q=2%2B2"),
])
func typedTextLeadsWhereTheComputersBrowserWouldGo(_ typed: String, _ address: String) {
  #expect(BrowserAddress.url(for: typed)?.absoluteString == address)
}

@Test(arguments: ["", "   ", "file:///etc/hosts", "javascript:1", "https://a:b@example.com"])
func whatIsNoWebPageOpensNothing(_ typed: String) {
  #expect(BrowserAddress.url(for: typed) == nil)
}

@Test func onlyTheComputersOwnPagesAreLocal() throws {
  func local(_ text: String) throws -> LocalPageAddress? {
    LocalPageAddress(try #require(URL(string: text)))
  }
  let page = try #require(try local("http://localhost:5173/a%20b?q=1#top"))
  #expect(page.authority == "localhost:5173" && page.port == 5173)
  #expect(page.path == "/a%20b?q=1#top")
  #expect(try local("http://127.0.0.1")?.port == 80)
  #expect(try local("http://app.localhost:3000")?.authority == "app.localhost:3000")
  #expect(try local("https://localhost:3000") == nil)
  #expect(try local("http://localhost.example.com") == nil)
  #expect(try local("http://192.168.1.4:3000") == nil)
}

@Test func pagesAreGroupedByDayAndFound() {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = TimeZone(secondsFromGMT: 0)!
  let now = Date(timeIntervalSince1970: 1_800_000_000)
  let hour = 3_600_000.0
  func page(_ id: String, _ hoursAgo: Double, open: Bool = false) -> BrowserPageEntry {
    BrowserPageEntry(
      id: id, title: "Page \(id)", address: "https://\(id).dev/", open: open,
      visitedAtMs: now.timeIntervalSince1970 * 1000 - hoursAgo * hour)
  }
  let all = [page("a", 200), page("b", 1), page("c", 24), page("d", 0, open: true), page("e", 25)]
  let pages = BrowserPages(all, now: now, calendar: calendar)
  #expect(pages.open.map(\.id) == ["d"])
  #expect(pages.visits.map { $0.pages.map(\.id) } == [["b"], ["c", "e"], ["a"]])
  #expect(pages.visits.map(\.day).prefix(2) == [.today, .yesterday])
  let found = BrowserPages(all, matching: "PAGE c.dev", now: now, calendar: calendar)
  #expect(found.open.isEmpty && found.visits.flatMap(\.pages).map(\.id) == ["c"])
}

@Test func aSiteKeepsItsLetterAndColor() {
  func mark(_ title: String, _ address: String) -> SiteMark {
    SiteMark(title: title, address: address, colors: 5)
  }
  #expect(mark("CSS grid", "https://developer.mozilla.org/x").letter == "M")
  #expect(mark("Hooks", "https://react.dev/a") == mark("Other", "https://react.dev/b"))
  #expect(mark("News", "https://www.bbc.co.uk/").letter == "B")
  #expect(
    mark("Nessa", "http://localhost:5173/") == SiteMark(title: "Nessa", address: "", colors: 5))
  #expect(mark("Nessa", "http://localhost:5173/").letter == "N")
  #expect(mark("Nessa", "http://localhost:5173/").color == nil)
}
