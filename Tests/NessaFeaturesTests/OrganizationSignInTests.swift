import Foundation
import Testing

@testable import NessaFeatures

/// The order things happened in, across the fakes.
private actor Journal {
  var entries: [String] = []
  func note(_ entry: String) { entries.append(entry) }
}

private actor Store: HostedOrganizationStoring {
  let journal: Journal
  var kept: HostedOrganization?
  init(_ journal: Journal, kept: HostedOrganization? = nil) {
    self.journal = journal
    self.kept = kept
  }
  func load() -> HostedOrganization? { kept }
  func save(_ organization: HostedOrganization) async {
    kept = organization
    await journal.note("save \(organization.origin)")
  }
  func remove() async {
    kept = nil
    await journal.note("remove")
  }
}

private struct Signing: HostedSigningIn {
  let journal: Journal
  var failure: OrganizationSignInFailure?
  func signIn(_ typed: String) async throws -> String {
    await journal.note("sign in \(typed)")
    if let failure { throw failure }
    return "https://" + typed
  }
  func signOut(_ origin: String) async throws { await journal.note("sign out \(origin)") }
}

@Test func signingInKeepsTheOrganizationOnlyOnceTheSignInIsKept() async throws {
  let journal = Journal()
  let store = Store(journal)
  let signIn = OrganizationSignIn(store: store, signing: Signing(journal: journal))
  let organization = try await signIn.signIn("  nessa.example.com \n")
  #expect(organization == HostedOrganization(origin: "https://nessa.example.com"))
  #expect(organization.name == "nessa.example.com")
  #expect(await journal.entries == ["sign in nessa.example.com", "save https://nessa.example.com"])
  #expect(try await signIn.current() == organization)
}

@Test func aSignInThatFailsKeepsNoOrganization() async {
  let journal = Journal()
  let store = Store(journal)
  let signIn = OrganizationSignIn(
    store: store, signing: Signing(journal: journal, failure: .notFinished))
  await #expect(throws: OrganizationSignInFailure.notFinished) {
    try await signIn.signIn("nessa.example.com")
  }
  #expect(await store.kept == nil)
}

@Test func signingOutRemovesTheRecordBeforeForgettingTheSignIn() async throws {
  let journal = Journal()
  let store = Store(journal, kept: HostedOrganization(origin: "https://nessa.example.com"))
  let signIn = OrganizationSignIn(store: store, signing: Signing(journal: journal))
  try await signIn.signOut()
  #expect(await journal.entries == ["remove", "sign out https://nessa.example.com"])
  #expect(await store.kept == nil)
}

/// A session that answers every request with `answer` and records it.
private final class Exchange: GatewayProductExchange, @unchecked Sendable {
  private let lock = NSLock()
  private var sentValue: [(String, Data)] = []
  var answer = Data(#"{"ok":true}"#.utf8)
  var sent: [(String, Data)] { lock.withLock { sentValue } }
  func ready() async throws -> Data { Data("{}".utf8) }
  func request(method: String, parameters: Data) async throws -> Data {
    lock.withLock { sentValue.append((method, parameters)) }
    return answer
  }
  func events() async throws -> [Data] { [] }
  func requestClose() {}
  func close() async -> GatewayProductCloseObservation { .init(released: true, failure: nil) }
}

/// Tokens due at each of `dues` in turn, then signed out.
private actor Tokens: HostedTokenSource {
  var dues: [UInt64]
  var params: [Result<Data, HostedRefreshFailure>]
  init(dues: [UInt64], params: [Result<Data, HostedRefreshFailure>]) {
    self.dues = dues
    self.params = params
  }
  func refreshDueInMs() throws -> UInt64 {
    guard !dues.isEmpty else { throw HostedRefreshFailure.signedOut }
    return dues.removeFirst()
  }
  func sessionRefreshParams() throws -> Data {
    guard !params.isEmpty else { throw HostedRefreshFailure.signedOut }
    return try params.removeFirst().get()
  }
}

private actor Sleeps {
  var slept: [Duration] = []
  func note(_ duration: Duration) { slept.append(duration) }
}

@Test func aHostedSessionIsRefreshedWhenEachTokenIsDueAndStopsOnceSignedOut() async {
  let exchange = Exchange()
  let tokens = Tokens(
    dues: [120_000, 0],
    params: [.success(Data(#"{"identityToken":"t1"}"#.utf8)), .success(Data(#"{"identityToken":"t2"}"#.utf8))])
  let sleeps = Sleeps()
  await FreshHostedExchange.keepFresh(
    exchange: exchange, tokens: tokens, sleep: { await sleeps.note($0) })
  #expect(await sleeps.slept == [.milliseconds(120_000), .milliseconds(0)])
  #expect(exchange.sent.map(\.0) == ["connection.refresh", "connection.refresh"])
  #expect(exchange.sent.map { String(decoding: $0.1, as: UTF8.self) }
    == [#"{"identityToken":"t1"}"#, #"{"identityToken":"t2"}"#])
}

@Test func aRefreshTheProviderDidNotAnswerIsTriedAgainLater() async {
  let exchange = Exchange()
  let tokens = Tokens(
    dues: [0, 0], params: [.failure(.unavailable), .success(Data("{}".utf8))])
  let sleeps = Sleeps()
  await FreshHostedExchange.keepFresh(
    exchange: exchange, tokens: tokens, sleep: { await sleeps.note($0) })
  #expect(await sleeps.slept == [.zero, FreshHostedExchange.retry, .zero])
  #expect(exchange.sent.count == 1)
}

@Test func aRefreshTheGatewayRefusedEndsRefreshing() async {
  let exchange = Exchange()
  exchange.answer = Data(#"{"ok":false,"error":{"code":"not_signed_in"}}"#.utf8)
  let tokens = Tokens(dues: [0, 0], params: [.success(Data("{}".utf8)), .success(Data("{}".utf8))])
  await FreshHostedExchange.keepFresh(exchange: exchange, tokens: tokens, sleep: { _ in })
  #expect(exchange.sent.count == 1)
}

@Test func refreshingStartsOnceReadyAndStopsWhenTheExchangeCloses() async throws {
  let inner = Exchange()
  let tokens = Tokens(dues: [0, 60_000], params: [.success(Data("{}".utf8))])
  let started = AsyncStream<Void>.makeStream()
  let fresh = FreshHostedExchange(inner, tokens: tokens) { duration in
    if duration > .zero {
      started.continuation.yield()
      try await Task.sleep(for: .seconds(3600))
    }
  }
  #expect(inner.sent.isEmpty)
  _ = try await fresh.ready()
  var waiting = started.stream.makeAsyncIterator()
  _ = await waiting.next()
  #expect(inner.sent.count == 1)
  _ = await fresh.close()
  #expect(inner.sent.count == 1)
}
