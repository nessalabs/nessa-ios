import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

actor SampleArtifacts: ArtifactsGateway {
  private struct Kept {
    /// Newest first.
    var versions: [LibraryArtifact]
    var openedAtMs = 0.0
  }
  private var library: [Kept] = []
  private var contents: [String: Data] = [:]

  init() {
    var library: [Kept] = []
    var contents: [String: Data] = [:]
    func keep(
      _ id: String, _ title: String, _ kind: LibraryArtifact.Kind, _ mediaType: String,
      _ name: String, _ versions: [(minutesAgo: Double, content: Data)]
    ) {
      let made = versions.enumerated().map { index, version in
        let digest = Self.digest(version.content)
        contents[digest] = version.content
        return LibraryArtifact(
          id: id, name: name, title: title, kind: kind, mediaType: mediaType,
          size: version.content.count, version: versions.count - index, digest: digest,
          chat: "00000000-0000-4000-8000-000000000002", chatTitle: "Weekend plans",
          recordedAtMs: sampleTime(minutesAgo: version.minutesAgo))
      }
      library.append(Kept(versions: made))
    }
    let day = 1_440.0
    keep(
      "art-1", "Open and closed issues", .dashboard, "application/vnd.nessa.dashboard+json",
      "issues.dashboard.json",
      [(0, SampleContent.dashboard(weeks: 8)), (200, SampleContent.dashboard(weeks: 6))])
    keep(
      "art-2", "Release plan", .document, "text/markdown", "release-plan.md",
      [(130, Data(SampleContent.plan.utf8))])
    keep(
      "art-3", "Nessa on iPhone", .page, "text/html", "iphone.html",
      [(day, Data(SampleContent.phones.utf8))])
    keep(
      "art-4", "Night scene for 4K", .image, "image/png", "night.png",
      [(6 * day, SampleContent.night)])
    keep(
      "art-5", "Split panes, try it", .page, "text/html", "panes.html",
      [(5 * day, Data(SampleContent.panes.utf8))])
    keep(
      "art-6", "What Nessa does", .slides, "application/pdf", "what-nessa-does.pdf",
      [(9 * day, SampleContent.slides)])
    self.library = library
    self.contents = contents
  }
  private static func digest(_ data: Data) -> String {
    "sha256:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  func artifacts(in project: String, matching filter: ArtifactFilter, after: String?)
    -> ArtifactPage
  {
    let matching = library.filter { kept in
      guard let newest = kept.versions.first else { return false }
      return (filter.kind == nil || newest.kind == filter.kind)
        && (filter.query.map { newest.title.localizedCaseInsensitiveContains($0) } ?? true)
    }
    let ordered = matching.enumerated().sorted { a, b in
      filter.sort == .recent && a.element.openedAtMs != b.element.openedAtMs
        ? a.element.openedAtMs > b.element.openedAtMs : a.offset < b.offset
    }
    let there = Set(library.compactMap(\.versions.first?.kind))
    return ArtifactPage(
      items: ordered.compactMap(\.element.versions.first),
      kinds: LibraryArtifact.Kind.allCases.filter(there.contains))
  }
  func versions(of id: String) throws -> [LibraryArtifact] {
    guard let kept = library.first(where: { $0.versions.first?.id == id }) else {
      throw WorkRefusal(code: "artifact_not_found")
    }
    return kept.versions
  }
  func read(_ artifact: LibraryArtifact, into sink: @escaping @Sendable (Data) throws -> Void)
    throws
  {
    guard let content = contents[artifact.digest] else { throw HeldFileError.notHeld }
    try sink(content)
  }
  func markOpened(_ id: String) {
    guard let index = library.firstIndex(where: { $0.versions.first?.id == id }) else { return }
    library[index].openedAtMs = sampleTime(minutesAgo: 0)
  }
}

private enum SampleContent {
  static func dashboard(weeks: Int) -> Data {
    let titles = [
      "Composer loses the draft after a restart", "Panes forget their width",
      "Search opens under the keyboard", "Add a way to rename a terminal",
      "Release signing fails on CI", "Window tint flickers on resize",
      "Links in a table can’t be tapped", "Show the branch in the chat’s header",
    ]
    let labels = [["bug"], ["bug", "desktop"], ["enhancement"], ["gateway"], ["desktop"], ["iphone"]]
    let end = CalendarDay("2026-12-28")?.number ?? 0
    let rows = (0..<(weeks * 9)).map { index -> String in
      let opened = end - (index * 7 / 9) - index % 3
      let closed = index % 14 < 9 ? "\"\(CalendarDay(number: opened + 1 + index % 6).text)\"" : "null"
      let tags = labels[index % labels.count].map { "\"\($0)\"" }.joined(separator: ",")
      return """
        {"number":\(3100 - index),"title":"\(titles[index % titles.count])",\
        "state":"\(closed == "null" ? "open" : "closed")","labels":[\(tags)],\
        "created":"\(CalendarDay(number: opened).text)","closed":\(closed)}
        """
    }
    return Data(
      """
      {"format":"nessa.dashboard/1","title":"Open and closed issues",
      "summary":"{closed} of {total} issues are closed, half of them within {days}.",
      "sources":[{"id":"issues","name":"Issues","rows":[\(rows.joined(separator: ","))]}],
      "metrics":[
      {"id":"total","label":"All issues","source":"issues","formula":{"count":{}}},
      {"id":"open","label":"Open","source":"issues","formula":{"count":{"where":{"state":"open"}}}},
      {"id":"closed","label":"Closed","source":"issues","formula":{"count":{"where":{"state":"closed"}}}},
      {"id":"share","label":"Closed share","source":"issues","formula":{"ratio":{"of":"closed","to":"total"}},"format":"percent"},
      {"id":"days","label":"Median days to close","source":"issues","formula":{"median":{"daysBetween":["created","closed"]}},"format":"days"},
      {"id":"weeks","label":"Opened per week","source":"issues","formula":{"perWeek":{"field":"created"}}},
      {"id":"labels","label":"Issues by label","source":"issues","formula":{"countBy":{"field":"labels","top":5}}},
      {"id":"list","label":"Open issues","source":"issues","formula":{"rows":{"where":{"state":"open"}}}}],
      "blocks":[
      {"kind":"stats","items":[{"metric":"open"},{"metric":"closed","of":"total"},{"metric":"days"},{"metric":"share","meter":true}]},
      {"kind":"trend","metric":"weeks"},
      {"kind":"donut","title":"Closed and open","metrics":["closed","open"],"center":"share"},
      {"kind":"bars","metric":"labels"},{"kind":"table","metric":"list"}]}
      """.utf8)
  }

  static let plan = """
    # Release plan

    The iPhone app follows the desktop by one week.

    ## Before the release

    - Sign the build on the release machine
    - Check every screen at the largest text size
    - Read the notes once more, out loud

    ## On the day

    1. Publish the desktop build
    2. Wait for the first ten updates
    3. Send the iPhone build to review

    > Nothing goes out on a Friday.
    """

  static let phones = """
    <style>body{margin:0;background:#0A0A0A;color:#FAFAFA;font:16px -apple-system;padding:24px}
    h1{font-size:26px;margin:0 0 20px}div{display:flex;gap:14px}i{flex:1;height:220px;
    background:#1C1C1E;border-radius:22px}i:nth-child(1){background:#2A6FD0}</style>
    <h1>Nessa on iPhone</h1><div><i></i><i></i><i></i></div>
    <p>Three screens, one row. <a href="https://example.com">Read more</a></p>
    """
  static let panes = """
    <style>body{margin:0;background:#0A0A0A;color:#FAFAFA;font:16px -apple-system;height:100vh;
    display:flex;gap:8px;padding:8px;box-sizing:border-box}button{flex:1;border:0;font:inherit;
    border-radius:14px;background:#1C1C1E;color:inherit;transition:flex .25s}</style>
    <button>Chat</button><button>Files</button><button>Terminal</button>
    <script>for(const b of document.querySelectorAll("button"))b.onclick=()=>{
    for(const o of document.querySelectorAll("button"))o.style.flex=o===b?3:1}</script>
    """

  static let night: Data = {
    let width = 1_280
    let height = 880
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return Data() }
    scene(in: context, width: CGFloat(width), height: CGFloat(height))
    let output = NSMutableData()
    guard let image = context.makeImage(),
      let destination = CGImageDestinationCreateWithData(
        output, UTType.png.identifier as CFString, 1, nil)
    else { return Data() }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination) ? output as Data : Data()
  }()

  static let slides: Data = {
    let output = NSMutableData()
    var page = CGRect(x: 0, y: 0, width: 960, height: 540)
    guard let consumer = CGDataConsumer(data: output),
      let context = CGContext(consumer: consumer, mediaBox: &page, nil)
    else { return Data() }
    for slide in 0..<3 {
      context.beginPDFPage(nil)
      context.setFillColor(red: 0.93, green: 0.91, blue: 0.87, alpha: 1)
      context.fill(page)
      context.setFillColor(red: 0.17, green: 0.16, blue: 0.15, alpha: 1)
      context.fill(CGRect(x: 90, y: 360, width: 420 - slide * 60, height: 46))
      context.setFillColor(red: 0.55, green: 0.52, blue: 0.48, alpha: 1)
      context.fill(CGRect(x: 90, y: 300, width: 300, height: 22))
      context.setFillColor(red: 0.8, green: 0.41, blue: 0.27, alpha: 1)
      context.fillEllipse(in: CGRect(x: 640, y: 150 + slide * 40, width: 190, height: 190))
      context.endPDFPage()
    }
    context.closePDF()
    return output as Data
  }()

  private static func scene(in context: CGContext, width: CGFloat, height: CGFloat) {
    func ridge(_ points: [(CGFloat, CGFloat)], red: CGFloat, green: CGFloat, blue: CGFloat) {
      context.setFillColor(red: red, green: green, blue: blue, alpha: 1)
      context.addLines(between: points.map { CGPoint(x: $0.0 * width, y: $0.1 * height) })
      context.fillPath()
    }
    context.setFillColor(red: 0.11, green: 0.17, blue: 0.27, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.setFillColor(red: 0.94, green: 0.89, blue: 0.76, alpha: 1)
    context.fillEllipse(in: CGRect(x: width * 0.68, y: height * 0.66, width: 130, height: 130))
    ridge(
      [(0, 0), (0, 0.26), (0.21, 0.55), (0.37, 0.33), (0.56, 0.67), (1, 0.13), (1, 0)],
      red: 0.2, green: 0.31, blue: 0.43)
    ridge(
      [(0, 0), (0, 0.13), (0.29, 0.33), (0.54, 0.16), (0.75, 0.31), (1, 0.13), (1, 0)],
      red: 0.09, green: 0.13, blue: 0.2)
  }
}
