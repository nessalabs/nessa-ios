import Foundation
import Testing

@testable import NessaFeatures

private let page = LocalPageAddress(URL(string: "http://127.0.0.1:5173/")!)!
private let relay = LocalPageRelay(
  address: page, servedPort: 5174, cookie: ("nessa-page", "secret"))

private func head(_ headers: [LocalPageHeader], method: String = "GET", target: String = "/a?b=1")
  -> LocalPageRequestHead
{
  LocalPageRequestHead(method: method, target: target, headers: headers, body: Data())
}

@Test func requestsAreReadHoweverTheyAreCut() throws {
  let sent = Data(
    ("POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\n\r\nhello"
      + "GET /b HTTP/1.1\r\nHost: localhost\r\n\r\n"
      + "POST /c HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n2;x=1\r\nde\r\n0\r\n\r\n")
      .utf8)
  for step in [1, 7, sent.count] {
    var reader = LocalPageRequestReader()
    var read: [LocalPageRequestHead] = []
    for start in stride(from: 0, to: sent.count, by: step) {
      reader.take(sent[start..<min(sent.count, start + step)])
      while let next = try reader.next() { read.append(next) }
    }
    #expect(read.map(\.target) == ["/a", "/b", "/c"])
    #expect(read.map { String(decoding: $0.body, as: UTF8.self) } == ["hello", "", "abcde"])
    #expect(try reader.next() == nil)
  }
}

@Test func whatIsNoRequestIsRefused() {
  func status(_ text: String) -> Int? {
    var reader = LocalPageRequestReader()
    reader.take(Data(text.utf8))
    do {
      _ = try reader.next()
      return nil
    } catch { return (error as? LocalPageRequestReader.Failure)?.status }
  }
  #expect(status("nonsense\r\n\r\n") == 400)
  #expect(status("GET / HTTP/1.1\r\nno colon\r\n\r\n") == 400)
  #expect(status("POST / HTTP/1.1\r\nContent-Length: -1\r\n\r\n") == 400)
  #expect(status("POST / HTTP/1.1\r\nContent-Length: 99999\r\n\r\n") == 413)
  #expect(status(String(repeating: "a", count: 70_000)) == 431)
  let chunked = "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n"
  #expect(status(chunked + "1\r\na\r\n7fffffffffffffff\r\n") == 413)
  #expect(status(chunked + "1\r\na\r\n" + String(repeating: "0", count: 2_000)) == 400)
}

@Test func onlyARequestWithTheCookieIsPassedOnAndItsServerSeesItsOwnAddress() throws {
  #expect(relay.request(head([LocalPageHeader("Host", "localhost:5174")])) == nil)
  #expect(relay.request(head([LocalPageHeader("Cookie", "nessa-page=guess")])) == nil)
  let request = try #require(
    relay.request(
      head([
        LocalPageHeader("Host", "localhost:5174"), LocalPageHeader("Connection", "keep-alive"),
        LocalPageHeader("Cookie", "theme=dark; nessa-page=secret"),
        LocalPageHeader("Origin", "http://localhost:5174"),
        LocalPageHeader("Referer", "http://localhost:5174/x"),
      ])))
  #expect(request.port == 5173 && request.path == "/a?b=1" && request.body == nil)
  #expect(
    request.headers == [
      "cookie": "theme=dark", "origin": "http://localhost:5173",
      "referer": "http://localhost:5173/x",
    ])
  #expect(
    relay.request(head([LocalPageHeader("Cookie", "nessa-page=secret")]))?.headers.isEmpty == true)
}

@Test func anAnswerGoesBackAsIfTheServerGaveIt() {
  func text(_ data: Data) -> String { String(decoding: data, as: UTF8.self) }
  let answer = LocalPageAnswer(
    status: 302,
    headers: [
      LocalPageHeader("Location", "http://127.0.0.1:5173/login"),
      LocalPageHeader("Set-Cookie", "a=1"),
      LocalPageHeader("Set-Cookie", "b=2"), LocalPageHeader("Content-Length", "99"),
      LocalPageHeader("Transfer-Encoding", "chunked"), LocalPageHeader("X-Bad", "a\r\nb"),
    ], body: Data("moved".utf8))
  #expect(
    text(relay.bytes(answer, to: "GET"))
      == "HTTP/1.1 302 OK\r\nLocation: http://localhost:5174/login\r\nSet-Cookie: a=1\r\nSet-Cookie: b=2\r\nContent-Length: 5\r\n\r\nmoved"
  )
  #expect(text(relay.bytes(answer, to: "HEAD")).hasSuffix("Content-Length: 5\r\n\r\n"))
  #expect(
    !text(relay.bytes(LocalPageAnswer(status: 204, headers: [], body: Data()), to: "GET")).contains(
      "Content-Length"))
  let cut = LocalPageAnswer(status: 200, headers: [], body: Data("x".utf8), truncated: true)
  #expect(text(relay.bytes(cut, to: "GET")).contains("X-Nessa-Refusal: local_page_too_large"))
}

@Test func aServerIsFollowedByAnyNameItGivesItself() {
  func location(_ sent: String, port: Int = 5173) -> String? {
    let address = LocalPageAddress(URL(string: "http://127.0.0.1:\(port)/")!)!
    let relay = LocalPageRelay(address: address, servedPort: 5174, cookie: ("c", "s"))
    let answer = LocalPageAnswer(
      status: 302, headers: [LocalPageHeader("Location", sent)], body: Data())
    return String(decoding: relay.bytes(answer, to: "GET"), as: UTF8.self)
      .components(separatedBy: "\r\n").first { $0.hasPrefix("Location: ") }
      .map { String($0.dropFirst(10)) }
  }
  #expect(location("http://localhost:5173/a") == "http://localhost:5174/a")
  #expect(location("http://127.0.0.1:5173?b") == "http://localhost:5174?b")
  #expect(location("http://localhost/a", port: 80) == "http://localhost:5174/a")
  #expect(location("http://localhost:51730/a") == "http://localhost:51730/a")
  #expect(location("/a") == "/a")
}

@Test func headerBytesOutsideASCIITravelUnchanged() throws {
  let sent = Data("GET / HTTP/1.1\r\nX-Name: ".utf8) + Data([0xC3, 0xA9]) + Data("\r\n\r\n".utf8)
  var reader = LocalPageRequestReader()
  reader.take(sent)
  let value = try #require(try reader.next()?.headers.first("x-name"))
  #expect(value.unicodeScalars.map(\.value) == [0xC3, 0xA9])
  let answer = LocalPageAnswer(
    status: 200, headers: [LocalPageHeader("X-Name", value)], body: Data())
  #expect(relay.bytes(answer, to: "GET").range(of: Data([0x20, 0xC3, 0xA9, 0x0D])) != nil)
}
