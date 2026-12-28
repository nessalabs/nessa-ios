import Foundation

actor SampleBrowser: BrowserGateway {
  func pages(of project: String) -> [BrowserPageEntry] {
    func page(_ id: Int, _ title: String, _ address: String, open: Bool = false, ago: Double)
      -> BrowserPageEntry
    {
      BrowserPageEntry(
        id: "page-\(id)", title: title, address: address, open: open,
        visitedAtMs: sampleTime(minutesAgo: ago))
    }
    let day = 24.0 * 60
    return [
      page(1, "Nessa", "http://localhost:5173/", open: true, ago: 1),
      page(
        2, "useSyncExternalStore", "https://react.dev/reference/react/useSyncExternalStore",
        open: true, ago: 8),
      page(
        3, "Split panes, pull request 3102", "https://github.com/nessalabs/nessa-agent/pull/3102",
        ago: 12),
      page(
        4, "CSS grid, fr units",
        "https://developer.mozilla.org/en-US/docs/Web/CSS/CSS_grid_layout", ago: 34),
      page(5, "Vite, server options", "https://vite.dev/config/server-options", ago: day),
      page(6, "Rules of hooks", "https://react.dev/reference/rules/rules-of-hooks", ago: day + 90),
      page(7, "The box model", "https://web.dev/learn/css/box-model", ago: day * 9),
    ]
  }

  func load(_ request: LocalPageRequest, for project: String) throws -> LocalPageAnswer {
    guard request.port == 5173 else { throw WorkRefusal(code: "local_page_unreachable") }
    let html = LocalPageHeader("Content-Type", "text/html; charset=utf-8")
    if request.path == "/icon.svg" {
      return LocalPageAnswer(
        status: 200, headers: [LocalPageHeader("Content-Type", "image/svg+xml")],
        body: Data(Self.icon.utf8))
    }
    guard request.path == "/" else {
      return LocalPageAnswer(status: 404, headers: [html], body: Data("Not found".utf8))
    }
    return LocalPageAnswer(status: 200, headers: [html], body: Data(Self.home.utf8))
  }

  private static let icon = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32"><defs>
    <linearGradient id="g" x2="0" y2="1"><stop stop-color="#f9a86a"/>
    <stop offset="1" stop-color="#e6b6d2"/></linearGradient></defs>
    <rect width="32" height="32" rx="8" fill="url(#g)"/>
    <path d="M10.5 22V10l11 12V10" fill="none" stroke="#fff" stroke-width="3"
    stroke-linecap="round" stroke-linejoin="round"/></svg>
    """

  private static let home = """
    <!doctype html><html lang="en"><head><title>Nessa</title>
    <link rel="icon" type="image/svg+xml" href="/icon.svg">
    <meta name="viewport" content="width=device-width">
    <meta name="theme-color" content="#0b0b0c"><style>
    body{margin:0;background:#0b0b0c;color:#fafafa;font:15px -apple-system;padding:12px}
    header{display:flex;gap:8px;align-items:baseline;padding:4px 4px 12px}
    small{color:#8e8e93}main{display:grid;grid-template-columns:1fr 1fr;gap:8px}
    section{background:#161618;border-radius:12px;padding:12px;height:38vh;
    display:flex;flex-direction:column;gap:8px}
    i{display:block;height:8px;border-radius:4px;background:#3f3f46}
    b.sent{align-self:flex-end;width:60%;height:26px;border-radius:13px;background:#0071e3}
    </style></head><body><header><b>desktop-app</b><small>4 chats</small></header><main id="m">
    </main><script>
    for (const name of ["Split panes", "Signing on CI", "Traffic lights", "Window tint"])
      m.insertAdjacentHTML("beforeend", `<section><b>${name}</b><span style="flex:1"></span>
      <i style="width:90%"></i><i style="width:64%"></i><b class="sent"></b>
      <i style="width:80%"></i><i style="width:50%"></i></section>`)
    </script></body></html>
    """
}
