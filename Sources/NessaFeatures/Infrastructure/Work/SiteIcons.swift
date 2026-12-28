import CryptoKit
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// A site's own icon, and whether it is a full square rather than a mark on nothing.
struct SiteIcon: Sendable {
  let image: Image
  let fills: Bool
}

/// The icons of the sites in the browser's list, asked from each site itself and from no service
/// in between, without cookies. A web site's is kept on disk; one from the computer's own server
/// only while the app runs, because another project can be on the same port tomorrow.
actor SiteIcons {
  static let shared = SiteIcons(
    folder: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("SiteIcons", isDirectory: true))
  /// Pixels: the largest mark at three pixels a point.
  static let side = 168
  private static let largestPage = 256 * 1024
  private static let largestIcon = 1024 * 1024
  private static let keptFor: TimeInterval = 30 * 24 * 3600

  private let folder: URL
  private let session: URLSession
  /// A web site is the same from everywhere; a computer's own server only within its project.
  private struct Key: Hashable {
    let site: URL
    let gateway: GatewayID?
    let project: String?
  }
  private var found: [Key: Task<SiteIcon?, Never>] = [:]

  init(folder: URL) {
    self.folder = folder
    let settings = URLSessionConfiguration.ephemeral
    settings.httpCookieStorage = nil
    settings.timeoutIntervalForRequest = 10
    settings.timeoutIntervalForResource = 20
    session = URLSession(configuration: settings)
  }

  /// The icon of the site `address` is on; nil where it has none this phone can get. One asked
  /// for already is not asked for again.
  func icon(
    for address: String, gateway: GatewayID, project: String, browser: (any BrowserGateway)?
  ) async -> SiteIcon? {
    guard let page = URL(string: address), BrowserAddress.isWeb(page),
      let site = URL(string: "/", relativeTo: page)?.absoluteURL
    else { return nil }
    let local = LocalPageAddress(site)
    let key = Key(
      site: site, gateway: local == nil ? nil : gateway, project: local == nil ? nil : project)
    if let known = found[key] { return await known.value }
    let task = Task { await self.read(site, local: local, project: project, browser: browser) }
    found[key] = task
    let icon = await task.value
    // A server that wasn't running, or a phone that was offline, may answer the next time.
    if icon == nil { found[key] = nil }
    return icon
  }

  private func read(
    _ site: URL, local: LocalPageAddress?, project: String, browser: (any BrowserGateway)?
  ) async -> SiteIcon? {
    let file = folder.appendingPathComponent(
      SHA256.hash(data: Data(site.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined())
    if local == nil, let kept = kept(at: file) { return Self.icon(from: kept) }
    let page = await load(site, of: site, project: project, browser: browser, head: true)
    // A web site that turns this request down may still give its icon.
    if page == nil, local != nil { return nil }
    let links = SiteIconLinks.candidates(
      in: String(decoding: page ?? Data(), as: UTF8.self), at: site)
    for link in links.prefix(5) {
      guard
        let data = await load(link, of: site, project: project, browser: browser, head: false),
        let png = await Self.png(from: data), let icon = Self.icon(from: png)
      else { continue }
      if local == nil {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? png.write(to: file, options: .atomic)
      }
      return icon
    }
    return nil
  }

  private func kept(at file: URL) -> Data? {
    guard
      let written = try? file.resourceValues(forKeys: [.contentModificationDateKey])
        .contentModificationDate, Date.now.timeIntervalSince(written) < Self.keptFor
    else { return nil }
    return try? Data(contentsOf: file)
  }

  /// A page of the computer's own comes through the computer. A web site can't point into it.
  private func load(
    _ url: URL, of site: URL, project: String, browser: (any BrowserGateway)?, head: Bool
  ) async -> Data? {
    if let local = LocalPageAddress(url) {
      guard let home = LocalPageAddress(site), home.port == local.port, let browser else {
        return nil
      }
      let answer = try? await browser.load(
        LocalPageRequest(
          port: local.port, path: local.path,
          headers: ["Accept": head ? "text/html" : "image/*"]), for: project)
      return answer.flatMap { (200..<300).contains($0.status) && !$0.truncated ? $0.body : nil }
    }
    return try? await start(of: url, head: head)
  }

  /// A page only up to the end of its head; an icon whole, unless it is unreasonably large.
  private func start(of url: URL, head: Bool) async throws -> Data? {
    let (bytes, response) = try await session.bytes(from: url)
    defer { bytes.task.cancel() }
    guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status)
    else { return nil }
    let end = Data("</head>".utf8)
    var data = Data()
    for try await byte in bytes {
      data.append(byte)
      if head {
        if data.count >= Self.largestPage { return data }
        if byte == UInt8(ascii: ">"), data.suffix(end.count).elementsEqual(end) { return data }
      } else if data.count > Self.largestIcon {
        return nil
      }
    }
    return data
  }

  // MARK: Reading a picture

  private static func png(from data: Data) async -> Data? {
    if let image = picture(from: data) { return encoded(image) }
    guard data.prefix(1024).range(of: Data("<svg".utf8)) != nil else { return nil }
    return await SiteDrawing.png(of: data, side: CGFloat(side) / 3)
  }

  /// The largest picture in the file (an .ico holds several), no larger than is ever shown.
  private static func picture(from data: Data) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    func width(_ index: Int) -> Int {
      let facts = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
      return facts?[kCGImagePropertyPixelWidth] as? Int ?? 0
    }
    guard let best = (0..<CGImageSourceGetCount(source)).max(by: { width($0) < width($1) }) else {
      return nil
    }
    return CGImageSourceCreateThumbnailAtIndex(
      source, best,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: side,
      ] as CFDictionary)
  }

  private static func encoded(_ image: CGImage) -> Data? {
    let data = NSMutableData()
    guard
      let file = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(file, image, nil)
    return CGImageDestinationFinalize(file) ? data as Data : nil
  }

  private static func icon(from png: Data) -> SiteIcon? {
    guard let image = picture(from: png) else { return nil }
    return SiteIcon(image: Image(decorative: image, scale: 1), fills: fills(image))
  }

  /// Whether the middle of every edge is painted, and the picture is sharp enough to be shown
  /// as large as the mark.
  private static func fills(_ image: CGImage) -> Bool {
    let side = 9
    guard image.width >= 64, image.width == image.height,
      let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return false }
    context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return false }
    let middle = side / 2
    return [(middle, 0), (middle, side - 1), (0, middle), (side - 1, middle)]
      .allSatisfy { x, y in pixels[(y * side + x) * 4 + 3] > 240 }
  }
}

/// Draws a site's SVG icon. As a picture inside a page it can run nothing and fetch nothing.
@MainActor private final class SiteDrawing: NSObject, WKNavigationDelegate {
  private let view: WKWebView
  private var finished: CheckedContinuation<Bool, Never>?

  private init(side: CGFloat) {
    let settings = WKWebViewConfiguration()
    settings.websiteDataStore = .nonPersistent()
    view = WKWebView(
      frame: CGRect(x: 0, y: 0, width: side, height: side), configuration: settings)
    super.init()
    #if os(iOS)
      view.isOpaque = false
      view.backgroundColor = .clear
      view.scrollView.backgroundColor = .clear
    #endif
    view.navigationDelegate = self
  }

  static func png(of svg: Data, side: CGFloat) async -> Data? {
    let drawing = SiteDrawing(side: side)
    let page = """
      <!doctype html><meta name="viewport" content="width=device-width">
      <style>*{margin:0}img{display:block;width:100vw;height:100vh;object-fit:contain}</style>
      <img src="data:image/svg+xml;base64,\(svg.base64EncodedString())">
      """
    let drawn = await withCheckedContinuation { waiting in
      drawing.finished = waiting
      drawing.view.loadHTMLString(page, baseURL: nil)
    }
    guard drawn, let image = try? await drawing.view.takeSnapshot(configuration: nil) else {
      return nil
    }
    #if os(iOS)
      return image.pngData()
    #else
      return image.tiffRepresentation
    #endif
  }

  private func finish(_ drawn: Bool) {
    finished?.resume(returning: drawn)
    finished = nil
  }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(true) }
  func webView(
    _ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error
  ) { finish(false) }
  func webView(
    _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: any Error
  ) { finish(false) }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { finish(false) }
}
