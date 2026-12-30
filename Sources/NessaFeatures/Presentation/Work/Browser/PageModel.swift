import Foundation
import NessaDesignSystem
import Observation
import WebKit

/// One opened page: the web view it runs in, where it is, and the servers of the computer's that
/// are reachable from this phone while it is open.
@MainActor @Observable final class PageModel: NSObject {
  struct Problem: Equatable {
    let title: String
    var detail: String?
  }
  /// What a page asks in a box of its own.
  struct Question {
    let text: String
    let choice: Bool
    let answer: (Bool) -> Void
  }

  private(set) var title = ""
  /// The page's own address: a local page's as the computer has it, not as the phone reaches it.
  private(set) var address: URL?
  private(set) var progress = 0.0
  private(set) var loading = false
  private(set) var canGoBack = false
  private(set) var canGoForward = false
  private(set) var problem: Problem?
  private(set) var question: Question?
  /// Whether anything of the page can be seen yet.
  private(set) var shown = false
  var local: Bool { address.flatMap(LocalPageAddress.init) != nil }

  @ObservationIgnored let view: WKWebView
  /// Opens an address no web view can, such as a mail or App Store one.
  @ObservationIgnored var leave: (URL) -> Void = { _ in }
  private let project: String
  /// The computer as it is reached now; a page outlives one connection.
  @ObservationIgnored var browser: (any BrowserGateway)?
  @ObservationIgnored private var sites: [String: any LocalPageSite] = [:]
  @ObservationIgnored private var watched: [NSKeyValueObservation] = []
  @ObservationIgnored private var opening: Task<Void, Never>?
  @ObservationIgnored private var away = false

  init(project: String, browser: (any BrowserGateway)?) {
    self.project = project
    self.browser = browser
    let settings = WKWebViewConfiguration()
    #if os(iOS)
      settings.allowsInlineMediaPlayback = true
    #endif
    view = WKWebView(frame: .zero, configuration: settings)
    super.init()
    view.navigationDelegate = self
    view.uiDelegate = self
    view.allowsBackForwardNavigationGestures = true
    watch()
  }

  func open(_ url: URL) {
    opening?.cancel()
    problem = nil
    address = url
    guard let local = LocalPageAddress(url) else {
      view.load(URLRequest(url: url))
      return
    }
    loading = true
    opening = Task {
      do {
        let site = try await site(for: local)
        guard !Task.isCancelled else { return }
        view.load(URLRequest(url: local.served(by: site)))
      } catch {
        guard !Task.isCancelled else { return }
        loading = false
        problem = Self.problem((error as? WorkRefusal)?.code, at: local.authority)
      }
    }
  }

  func reload() {
    if problem != nil || view.url == nil {
      if let address { open(address) }
    } else {
      view.reload()
    }
  }

  func stop() {
    opening?.cancel()
    view.stopLoading()
    loading = false
  }

  func goBack() {
    problem = nil
    view.goBack()
  }
  func goForward() {
    problem = nil
    view.goForward()
  }

  /// The system closes this phone's own servers while the app is away.
  func moved(toBackground background: Bool) async {
    if background {
      away = true
      return
    }
    guard away else { return }
    away = false
    for site in sites.values { try? await site.resume() }
  }

  func answer(_ yes: Bool) {
    let asked = question
    question = nil
    asked?.answer(yes)
  }

  // MARK: The computer's own pages

  private func site(for local: LocalPageAddress) async throws -> any LocalPageSite {
    if let site = sites[local.authority] { return site }
    guard let browser else { throw WorkRefusal.notOffered }
    let site = try await browser.serve(local, of: project)
    var cookie: [HTTPCookiePropertyKey: Any] = [
      .name: site.cookie.name, .value: site.cookie.value, .domain: "localhost", .path: "/",
    ]
    cookie[HTTPCookiePropertyKey("HttpOnly")] = "TRUE"
    if let cookie = HTTPCookie(properties: cookie) {
      await view.configuration.websiteDataStore.httpCookieStore.setCookie(cookie)
    }
    try Task.checkCancellation()
    sites[local.authority] = site
    return site
  }

  /// The authority of the computer's server that answers at `url` on this phone.
  private func authority(serving url: URL) -> String? {
    guard LocalPageAddress(url) != nil else { return nil }
    return sites.first { $0.value.url.port == url.port }?.key
  }

  private func known(_ url: URL) -> URL {
    guard let authority = authority(serving: url) else { return url }
    return LocalPageAddress(url)?.known(as: authority) ?? url
  }

  // MARK: What the web view says

  private func watch() {
    watched = [
      view.observe(\.title) { [weak self] _, _ in self?.told { $0.title = $0.view.title ?? "" } },
      view.observe(\.url) { [weak self] _, _ in
        self?.told { model in if let url = model.view.url { model.address = model.known(url) } }
      },
      view.observe(\.estimatedProgress) { [weak self] _, _ in
        self?.told { $0.progress = $0.view.estimatedProgress }
      },
      view.observe(\.isLoading) { [weak self] _, _ in self?.told { $0.loading = $0.view.isLoading }
      },
      view.observe(\.canGoBack) { [weak self] _, _ in
        self?.told { $0.canGoBack = $0.view.canGoBack }
      },
      view.observe(\.canGoForward) { [weak self] _, _ in
        self?.told { $0.canGoForward = $0.view.canGoForward }
      },
    ]
  }
  /// WebKit tells of its changes on the main thread.
  nonisolated private func told(_ change: @MainActor (PageModel) -> Void) {
    MainActor.assumeIsolated { change(self) }
  }

  private static func problem(_ code: String?, at site: String) -> Problem {
    switch code {
    case "local_page_unreachable":
      Problem(
        title: "Nothing is running on \(site)", detail: "Start it on your computer, then try again."
      )
    case "local_page_timeout": Problem(title: "\(site) didn’t answer")
    case "local_page_port_refused": Problem(title: "Your computer doesn’t share \(site)")
    case LocalPageRefusal.tooLarge: Problem(title: "This page is too large to show here")
    case LocalPageRefusal.notConnected: Problem(title: WorkCopy.notConnected)
    case WorkRefusal.notOffered.code: Problem(title: WorkCopy.notOffered)
    default: Problem(title: "Couldn’t open \(site)")
    }
  }

  private func failed(_ error: any Error) {
    let error = error as NSError
    // A page left for another, or one this screen itself turned down.
    if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled { return }
    if error.domain == "WebKitErrorDomain", error.code == 102 { return }
    let site = address.map { BrowserAddress.short($0.absoluteString) } ?? "the page"
    problem =
      error.code == NSURLErrorNotConnectedToInternet
      ? Problem(title: "You’re offline") : Self.problem(nil, at: site)
  }
}

extension PageModel: WKNavigationDelegate {
  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async
    -> WKNavigationActionPolicy
  {
    guard let url = action.request.url else { return .cancel }
    guard action.targetFrame?.isMainFrame != false else { return .allow }
    if !BrowserAddress.isWeb(url) {
      if ["about", "blob", "data"].contains(url.scheme ?? "") { return .allow }
      leave(url)
      return .cancel
    }
    // Another server of the computer's needs a way there first.
    if LocalPageAddress(url) != nil, authority(serving: url) == nil {
      open(url)
      return .cancel
    }
    return .allow
  }

  func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async
    -> WKNavigationResponsePolicy
  {
    guard response.isForMainFrame else { return .allow }
    let site = address.map { BrowserAddress.short($0.absoluteString) } ?? ""
    if let answer = response.response as? HTTPURLResponse,
      let code = answer.value(forHTTPHeaderField: LocalPageRelay.refusalHeader)
    {
      problem = Self.problem(code, at: site)
      return .cancel
    }
    guard response.canShowMIMEType else {
      problem = Problem(title: "This file can’t be shown here")
      return .cancel
    }
    return .allow
  }

  func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
    problem = nil
  }
  func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { shown = true }
  func webView(
    _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: any Error
  ) { failed(error) }
  func webView(
    _ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error
  ) { failed(error) }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }
}

extension PageModel: WKUIDelegate {
  /// A link for a new window opens here.
  func webView(
    _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
    for action: WKNavigationAction, windowFeatures: WKWindowFeatures
  ) -> WKWebView? {
    if let url = action.request.url { open(known(url)) }
    return nil
  }
  func webView(
    _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
    initiatedByFrame frame: WKFrameInfo
  ) async { _ = await ask(message, choice: false) }
  func webView(
    _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
    initiatedByFrame frame: WKFrameInfo
  ) async -> Bool { await ask(message, choice: true) }

  private func ask(_ text: String, choice: Bool) async -> Bool {
    answer(false)
    return await withCheckedContinuation { waiting in
      question = Question(text: text, choice: choice) { waiting.resume(returning: $0) }
    }
  }
}
