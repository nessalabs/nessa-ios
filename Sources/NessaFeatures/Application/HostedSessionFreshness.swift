import Foundation

/// The sign-in's tokens as the session needs them: when the kept sign-in is
/// due a refresh, and the parameters of a `connection.refresh` with a current
/// token. The native core owns both; the app only waits and sends.
public protocol HostedTokenSource: Sendable {
  /// Milliseconds until a refresh is due; zero once it is.
  func refreshDueInMs() async throws -> UInt64
  /// `connection.refresh` parameters with a current token, renewed first when due.
  func sessionRefreshParams() async throws -> Data
}

/// What a refresh failure means for the session.
public enum HostedRefreshFailure: Error, Equatable, Sendable {
  /// The provider ended the sign-in, or none is kept: stop refreshing.
  case signedOut
  /// The provider or gateway did not answer: try again later.
  case unavailable
}

/// A product exchange with a hosted gateway that sends `connection.refresh`
/// before each token ends, through the exchange itself, until it closes.
/// Refreshing starts once the session is ready. A signed-out answer stops
/// it; the gateway then ends the session when the last token does.
final class FreshHostedExchange: GatewayProductExchange, @unchecked Sendable {
  /// How long to wait before asking again after a refresh that did not answer.
  static let retry: Duration = .seconds(30)
  private let inner: any GatewayProductExchange
  private let tokens: any HostedTokenSource
  private let sleep: @Sendable (Duration) async throws -> Void
  private let lock = NSLock()
  private var keeping: Task<Void, Never>?
  private var closed = false

  init(
    _ inner: any GatewayProductExchange, tokens: any HostedTokenSource,
    sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
  ) {
    self.inner = inner
    self.tokens = tokens
    self.sleep = sleep
  }

  func ready() async throws -> Data {
    let ready = try await inner.ready()
    startKeeping()
    return ready
  }
  func request(method: String, parameters: Data) async throws -> Data {
    try await inner.request(method: method, parameters: parameters)
  }
  func events() async throws -> [Data] { try await inner.events() }
  func requestClose() {
    let task = lock.withLock { () -> Task<Void, Never>? in
      closed = true
      return keeping
    }
    task?.cancel()
    inner.requestClose()
  }
  func close() async -> GatewayProductCloseObservation {
    requestClose()
    return await inner.close()
  }

  private func startKeeping() {
    lock.withLock {
      guard !closed, keeping == nil else { return }
      keeping = Task { [inner, tokens, sleep] in
        await Self.keepFresh(exchange: inner, tokens: tokens, sleep: sleep)
      }
    }
  }

  /// Wait until a refresh is due, send it, and go again. Ends when cancelled
  /// or when the sign-in is gone.
  static func keepFresh(
    exchange: any GatewayProductExchange, tokens: any HostedTokenSource,
    sleep: @Sendable (Duration) async throws -> Void
  ) async {
    while !Task.isCancelled {
      let due: UInt64
      do { due = try await tokens.refreshDueInMs() } catch { return }
      do { try await sleep(.milliseconds(Int64(clamping: due))) } catch { return }
      do {
        let parameters = try await tokens.sessionRefreshParams()
        let answer = try await exchange.request(method: "connection.refresh", parameters: parameters)
        guard Self.accepted(answer) else { return }
      } catch HostedRefreshFailure.signedOut {
        return
      } catch {
        do { try await sleep(retry) } catch { return }
      }
    }
  }

  /// Whether the gateway took the refresh. A refused one (another person's
  /// token, or a token the provider no longer stands behind) ends refreshing.
  static func accepted(_ answer: Data) -> Bool {
    struct Answer: Decodable { let ok: Bool }
    return (try? JSONDecoder().decode(Answer.self, from: answer))?.ok == true
  }
}
