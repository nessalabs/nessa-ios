import Foundation

actor SampleBrowser: BrowserGateway {
  func pages(of project: String) -> [BrowserPageEntry] {
    [
      BrowserPageEntry(
        id: "page-1", title: "Nessa", address: "http://localhost:5173/", open: true,
        visitedAtMs: sampleTime(minutesAgo: 1)),
      BrowserPageEntry(
        id: "page-2", title: "useSyncExternalStore",
        address: "https://react.dev/reference/react/useSyncExternalStore", open: true,
        visitedAtMs: sampleTime(minutesAgo: 8)),
      BrowserPageEntry(
        id: "page-3", title: "CSS grid, fr units", address: "https://developer.mozilla.org/",
        open: false, visitedAtMs: sampleTime(minutesAgo: 50)),
    ]
  }
  func load(_ request: LocalPageRequest, for project: String) -> LocalPageAnswer {
    LocalPageAnswer(
      status: 200, headers: ["content-type": "text/html; charset=utf-8"],
      body: Data(
        "<html><head><meta name=viewport content=\"width=device-width\"></head><body style=\"font:17px -apple-system\"><h1>Running on your computer</h1></body></html>".utf8))
  }
}
