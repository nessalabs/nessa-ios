import Foundation

/// Reads the requests a web view sends over one connection, however they are cut into pieces.
struct LocalPageRequestReader {
  struct Failure: Error, Equatable { let status: Int }
  /// The largest body the computer takes in one request.
  static let largestBody = 32 * 1024
  private static let largestHead = 64 * 1024
  private static let longestChunkLine = 1024
  private var held = Data()

  mutating func take(_ data: Data) { held.append(data) }

  /// The next whole request, or nil until more arrives.
  mutating func next() throws -> LocalPageRequestHead? {
    guard let end = held.range(of: Data("\r\n\r\n".utf8)) else {
      if held.count > Self.largestHead { throw Failure(status: 431) }
      return nil
    }
    // Bytes outside ASCII travel as Latin-1, both ways.
    var lines = (String(data: held[held.startIndex..<end.lowerBound], encoding: .isoLatin1) ?? "")
      .components(separatedBy: "\r\n")
    let first = lines.removeFirst().split(separator: " ")
    guard first.count == 3, first[2].hasPrefix("HTTP/1.") else { throw Failure(status: 400) }
    let headers = try lines.map { line -> LocalPageHeader in
      guard let colon = line.firstIndex(of: ":"), colon > line.startIndex else {
        throw Failure(status: 400)
      }
      return LocalPageHeader(
        String(line[..<colon]),
        line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
    }
    let rest = held[end.upperBound...]
    let body: Data
    let used: Data.Index
    if headers.first("transfer-encoding")?.lowercased().contains("chunked") == true {
      guard let (joined, after) = try Self.chunks(rest) else { return nil }
      (body, used) = (joined, after)
    } else {
      guard let length = Int(headers.first("content-length") ?? "0"), length >= 0 else {
        throw Failure(status: 400)
      }
      guard length <= Self.largestBody else { throw Failure(status: 413) }
      guard rest.count >= length else { return nil }
      used = rest.index(rest.startIndex, offsetBy: length)
      body = Data(rest[rest.startIndex..<used])
    }
    held = Data(held[used...])
    return LocalPageRequestHead(
      method: String(first[0]), target: String(first[1]), headers: headers, body: body)
  }

  /// A chunked body joined, and where it ends; nil until all of it is there.
  private static func chunks(_ data: Data) throws -> (Data, Data.Index)? {
    let newline = Data("\r\n".utf8)
    var joined = Data()
    var at = data.startIndex
    while true {
      guard let line = data[at...].range(of: newline) else {
        if data.endIndex - at > longestChunkLine { throw Failure(status: 400) }
        return nil
      }
      let size = String(decoding: data[at..<line.lowerBound], as: UTF8.self)
        .split(separator: ";").first.flatMap {
          Int($0.trimmingCharacters(in: .whitespaces), radix: 16)
        }
      guard let size, size >= 0 else { throw Failure(status: 400) }
      guard size <= largestBody - joined.count else { throw Failure(status: 413) }
      guard data.endIndex - line.upperBound >= size + 2 else { return nil }
      let end = line.upperBound + size
      joined.append(data[line.upperBound..<end])
      at = end + 2
      if size == 0 { return (joined, at) }
    }
  }
}

struct LocalPageRequestHead: Equatable {
  let method: String
  let target: String
  let headers: [LocalPageHeader]
  let body: Data
}

/// Passes one web view's requests on to a server on the computer, and its answers back, as if
/// the web view had asked that server itself.
struct LocalPageRelay: Sendable {
  static let refusalHeader = "X-Nessa-Refusal"
  let address: LocalPageAddress
  /// The port this phone listens on. It is the server's own unless something here has that one.
  let servedPort: Int
  let cookie: (name: String, value: String)

  /// The request for the computer; nil where it doesn't carry the cookie.
  func request(_ head: LocalPageRequestHead) -> LocalPageRequest? {
    var headers: [String: String] = [:]
    var allowed = false
    for header in head.headers {
      let name = header.name.lowercased()
      var value = header.value
      switch name {
      case let name where Self.dropped.contains(name): continue
      case "cookie":
        let cookies = value.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        let own = "\(cookie.name)=\(cookie.value)"
        allowed = allowed || cookies.contains(own)
        value = cookies.filter { !$0.hasPrefix("\(cookie.name)=") }.joined(separator: "; ")
        if value.isEmpty { continue }
      case "origin", "referer": value = swapped(value, from: [served], to: asked)
      default: break
      }
      headers[name] = headers[name].map { $0 + (name == "cookie" ? "; " : ", ") + value } ?? value
    }
    guard allowed, head.target.hasPrefix("/") else { return nil }
    return LocalPageRequest(
      port: address.port, method: head.method, path: head.target, headers: headers,
      body: head.body.isEmpty ? nil : head.body)
  }

  /// An answer's bytes for the web view.
  func bytes(_ answer: LocalPageAnswer, to method: String) -> Data {
    guard !answer.truncated else { return refusal(LocalPageRefusal.tooLarge) }
    let headers = answer.headers.compactMap { header -> LocalPageHeader? in
      let name = header.name.lowercased()
      if Self.dropped.contains(name) || name == "strict-transport-security" { return nil }
      if name == "location" {
        return LocalPageHeader(header.name, swapped(header.value, from: known, to: served))
      }
      return header
    }
    let bodiless = method == "HEAD" || answer.status == 204 || answer.status == 304
    return Self.response(
      answer.status, headers: headers, length: answer.body.count,
      body: bodiless ? Data() : answer.body, counted: answer.status != 204)
  }

  /// What the web view gets where the computer refused, with the reason for the screen to say.
  func refusal(_ code: String) -> Data {
    Self.response(
      502, headers: [LocalPageHeader(Self.refusalHeader, code)], length: 0, body: Data())
  }

  static func failure(_ status: Int) -> Data {
    response(status, headers: [LocalPageHeader("Connection", "close")], length: 0, body: Data())
  }

  private static func response(
    _ status: Int, headers: [LocalPageHeader], length: Int, body: Data, counted: Bool = true
  ) -> Data {
    var head = "HTTP/1.1 \(status) \(status < 400 ? "OK" : "Error")\r\n"
    for header in headers where !header.value.contains(where: \.isNewline) {
      head += "\(header.name): \(header.value)\r\n"
    }
    if counted { head += "Content-Length: \(length)\r\n" }
    head += "\r\n"
    return (head.data(using: .isoLatin1) ?? Data(head.utf8)) + body
  }

  /// The address the server sees itself asked by: the computer names it so in every request.
  private var asked: String { Self.origin("localhost", address.port) }
  /// The addresses the server may call itself by.
  private var known: [String] {
    ["http://\(address.authority)", "http://localhost:\(address.port)", asked]
      + [Self.origin("127.0.0.1", address.port)]
  }
  private static func origin(_ host: String, _ port: Int) -> String {
    port == 80 ? "http://\(host)" : "http://\(host):\(port)"
  }
  private var served: String { "http://localhost:\(servedPort)" }
  private func swapped(_ value: String, from: [String], to: String) -> String {
    for start in from where value.hasPrefix(start) {
      let rest = value.dropFirst(start.count)
      if rest.first.map({ "/?#".contains($0) }) ?? true { return to + rest }
    }
    return value
  }

  /// Headers about one connection, which end where it does.
  private static let dropped: Set<String> = [
    "host",
    "connection", "keep-alive", "proxy-authenticate", "proxy-authorization", "te", "trailer",
    "transfer-encoding", "upgrade", "content-length", "proxy-connection",
  ]
}

extension [LocalPageHeader] {
  func first(_ name: String) -> String? {
    first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
  }
}

/// Why a page of the computer's couldn't be had, beyond the codes the computer gives.
enum LocalPageRefusal {
  static let tooLarge = "local_page_too_large"
  static let notConnected = "disconnected"
}
