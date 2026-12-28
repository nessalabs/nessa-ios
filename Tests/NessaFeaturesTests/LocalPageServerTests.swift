#if canImport(Network)
  import Foundation
  import Testing

  @testable import NessaFeatures

  /// Two screens of one address, whose web views share their cookies.
  @Test func eachOpenScreenOfOneAddressStillAnswers() async throws {
    let address = try #require(LocalPageAddress(URL(string: "http://localhost:5173/")!))
    func open(_ text: String) async throws -> LocalPageServer {
      let server = LocalPageServer(address: address) { _ in
        LocalPageAnswer(status: 200, headers: [], body: Data(text.utf8))
      }
      try await server.start()
      return server
    }
    let first = try await open("first")
    let second = try await open("second")
    var jar: [String: String] = [:]
    for site in [first, second] { jar[site.cookie.name] = site.cookie.value }

    func ask(_ site: LocalPageServer, cookies: [String: String]) async throws -> (Int, String) {
      let port = try #require(site.url.port)
      var request = URLRequest(url: try #require(URL(string: "http://127.0.0.1:\(port)/")))
      request.httpShouldHandleCookies = false
      request.setValue(
        cookies.map { "\($0.key)=\($0.value)" }.joined(separator: "; "),
        forHTTPHeaderField: "Cookie")
      let (body, answer) = try await URLSession(configuration: .ephemeral).data(for: request)
      return ((answer as? HTTPURLResponse)?.statusCode ?? 0, String(decoding: body, as: UTF8.self))
    }
    #expect(try await ask(first, cookies: jar) == (200, "first"))
    #expect(try await ask(second, cookies: jar) == (200, "second"))
    #expect(try await ask(first, cookies: [:]).0 == 403)
  }
#endif
