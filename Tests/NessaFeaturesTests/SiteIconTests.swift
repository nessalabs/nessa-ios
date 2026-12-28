import Foundation
import Testing

@testable import NessaFeatures

private let site = URL(string: "https://react.dev/")!

@Test func aSitesSharpestIconIsTriedFirst() {
  let page = """
    <head><LINK rel='icon' sizes="16x16" href="/small.png?a=1&amp;b=2">
    <link rel="stylesheet" href="/icon.css"><link rel="mask-icon" href="/mask.svg">
    <link rel="shortcut icon" href=/large.png sizes=96x96>
    <link rel="icon" type="image/svg+xml" href="//cdn.react.dev/mark">
    <link rel="apple-touch-icon" href="touch.png"><link rel="icon" href="data:image/png,x">
    """
  #expect(
    SiteIconLinks.candidates(in: page, at: site).map(\.absoluteString) == [
      "https://react.dev/touch.png", "https://cdn.react.dev/mark", "https://react.dev/large.png",
      "https://react.dev/small.png?a=1&b=2", "https://react.dev/apple-touch-icon.png",
      "https://react.dev/favicon.ico",
    ])
}

@Test func aSiteThatNamesNoIconHasTheUsualPlacesTried() {
  #expect(
    SiteIconLinks.candidates(in: "<html><link rel=icon", at: site).map(\.path) == [
      "/apple-touch-icon.png", "/favicon.ico",
    ])
}

private actor LocalServer: BrowserGateway {
  private(set) var asked: [String] = []
  let running: Bool
  init(running: Bool) { self.running = running }
  func pages(of project: String) -> [BrowserPageEntry] { [] }
  func serve(_ address: LocalPageAddress, of project: String) async throws -> any LocalPageSite {
    throw WorkRefusal.notOffered
  }
  func load(_ request: LocalPageRequest, for project: String) throws -> LocalPageAnswer {
    asked.append(request.path)
    guard running else { throw WorkRefusal(code: "local_page_unreachable") }
    if request.path == "/" {
      return LocalPageAnswer(
        status: 200, headers: [],
        body: Data("<link rel=icon href=/i.png><link rel=icon href=http://localhost:9/x>".utf8))
    }
    let pixel =
      "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
    return LocalPageAnswer(status: 200, headers: [], body: Data(base64Encoded: pixel)!)
  }
}

@Test func anIconOfTheComputersOwnPageComesThroughTheComputerOnce() async {
  let icons = SiteIcons(folder: FileManager.default.temporaryDirectory)
  let server = LocalServer(running: true)
  for path in ["/", "/settings"] {
    let icon = await icons.icon(
      for: "http://localhost:5173" + path, gateway: here, project: "one", browser: server)
    #expect(icon?.fills == false)
  }
  #expect(await server.asked == ["/", "/i.png"])
}

@Test func aServerThatWasNotRunningIsAskedAgain() async {
  let icons = SiteIcons(folder: FileManager.default.temporaryDirectory)
  let server = LocalServer(running: false)
  for _ in 0..<2 {
    #expect(
      await icons.icon(for: "http://localhost:5173/", gateway: here, project: "one", browser: server) == nil)
  }
  #expect(await server.asked == ["/", "/"])
}

@Test func twoComputersOnTheSameAddressKeepTheirOwnIcons() async {
  let icons = SiteIcons(folder: FileManager.default.temporaryDirectory)
  let other = LocalServer(running: true)
  for (gateway, server) in [(here, LocalServer(running: true)), (GatewayID.standIn("b"), other)] {
    _ = await icons.icon(
      for: "http://localhost:5173/", gateway: gateway, project: "default", browser: server)
  }
  #expect(await other.asked == ["/", "/i.png"])
}

private let here = GatewayID.standIn("a")
