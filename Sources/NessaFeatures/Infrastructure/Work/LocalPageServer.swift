import Foundation
import Network

extension BrowserGateway {
  func serve(_ address: LocalPageAddress, of project: String) async throws -> any LocalPageSite {
    let server = LocalPageServer(address: address) { try await load($0, for: project) }
    try await server.start()
    return server
  }
}

/// A small web server on this phone's own loopback. The web view asks it as it would ask the
/// server on the computer, so a page keeps its address, its cookies and its links; each request
/// is carried to the computer and answered from there.
final class LocalPageServer: LocalPageSite {
  /// One for every server while the app runs: cookies don't tell ports or screens apart, so
  /// servers with cookies of their own would overwrite each other's.
  var cookie: (name: String, value: String) { Self.cookie }
  private static let cookie = (name: "nessa-page", value: UUID().uuidString)
  private let address: LocalPageAddress
  private let load: @Sendable (LocalPageRequest) async throws -> LocalPageAnswer
  private let listening = LocalPageListening()

  init(
    address: LocalPageAddress,
    load: @escaping @Sendable (LocalPageRequest) async throws -> LocalPageAnswer
  ) {
    self.address = address
    self.load = load
  }

  var url: URL {
    URL(string: "http://localhost:\(listening.port)\(address.path)")
      ?? URL(string: "http://localhost:\(listening.port)/")!
  }

  /// Listens on the server's own port, or on a free one where something on the phone has it.
  func start() async throws {
    // A simulator's ports are the computer's own, where the server itself has this one.
    #if !targetEnvironment(simulator)
      let own = UInt16(exactly: address.port).flatMap(NWEndpoint.Port.init(rawValue:))
      if let own, own.rawValue >= 1024, (try? await listen(on: own)) != nil { return }
    #endif
    try await listen(on: .any)
  }

  func resume() async throws {
    let port = NWEndpoint.Port(rawValue: listening.port) ?? .any
    listening.stop()
    do { try await listen(on: port, again: true) } catch {
      // The port the system took back can take a moment to be free.
      try await Task.sleep(for: .milliseconds(300))
      try await listen(on: port, again: true)
    }
  }

  deinit { listening.stop() }

  /// `again` takes back a port this server just had. Otherwise a port in use is refused, so no
  /// two servers answer at one.
  private func listen(on port: NWEndpoint.Port, again: Bool = false) async throws {
    let parameters = NWParameters.tcp
    parameters.allowLocalEndpointReuse = again
    parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
    let listener = try NWListener(using: parameters)
    listener.newConnectionHandler = { [address, cookie, load, weak listener] connection in
      let relay = LocalPageRelay(
        address: address, servedPort: Int(listener?.port?.rawValue ?? port.rawValue), cookie: cookie
      )
      let answering = Task {
        await LocalPageConnection(connection: connection, relay: relay, load: load).answer()
      }
      connection.stateUpdateHandler = { state in
        switch state {
        case .failed, .cancelled: answering.cancel()
        default: break
        }
      }
      connection.start(queue: Self.queue)
    }
    try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, any Error>) in
      listener.stateUpdateHandler = { state in
        switch state {
        case .ready:
          listener.stateUpdateHandler = nil
          waiter.resume()
        case .failed(let error), .waiting(let error):
          listener.stateUpdateHandler = nil
          listener.cancel()
          waiter.resume(throwing: error)
        case .cancelled:
          listener.stateUpdateHandler = nil
          waiter.resume(throwing: CancellationError())
        default: break
        }
      }
      listener.start(queue: Self.queue)
    }
    listening.start(listener)
  }

  private static let queue = DispatchQueue(label: "nessa.local-pages")
}

/// The listener now in use, and the port it has.
private final class LocalPageListening: @unchecked Sendable {
  private let lock = NSLock()
  private var listener: NWListener?
  private var last: UInt16 = 0
  var port: UInt16 { lock.withLock { last } }
  func start(_ next: NWListener) {
    lock.withLock {
      listener = next
      last = next.port?.rawValue ?? last
    }
  }
  func stop() {
    lock.withLock {
      listener?.cancel()
      listener = nil
    }
  }
}

/// One connection of the web view: its requests answered one after the other.
private struct LocalPageConnection {
  let connection: NWConnection
  let relay: LocalPageRelay
  let load: @Sendable (LocalPageRequest) async throws -> LocalPageAnswer

  func answer() async {
    defer { connection.cancel() }
    var reader = LocalPageRequestReader()
    do {
      while !Task.isCancelled {
        while let head = try reader.next() { try await send(answer(head)) }
        guard let more = try await receive() else { return }
        reader.take(more)
      }
    } catch let failure as LocalPageRequestReader.Failure {
      try? await send(LocalPageRelay.failure(failure.status))
    } catch {}
  }

  private func answer(_ head: LocalPageRequestHead) async -> Data {
    guard let request = relay.request(head) else { return LocalPageRelay.failure(403) }
    do { return relay.bytes(try await load(request), to: head.method) } catch {
      return relay.refusal((error as? WorkRefusal)?.code ?? LocalPageRefusal.notConnected)
    }
  }

  private func receive() async throws -> Data? {
    try await withCheckedThrowingContinuation { waiter in
      connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) {
        data, _, ended, error in
        if let error { return waiter.resume(throwing: error) }
        if let data, !data.isEmpty { return waiter.resume(returning: data) }
        waiter.resume(returning: ended ? nil : Data())
      }
    }
  }
  private func send(_ data: Data) async throws {
    try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, any Error>) in
      connection.send(
        content: data,
        completion: .contentProcessed { error in
          if let error { waiter.resume(throwing: error) } else { waiter.resume() }
        })
    }
  }
}
