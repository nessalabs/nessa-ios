#if os(macOS)
  import Foundation
  import Network
  import Synchronization
  import Testing

  final class RecoveryRoute: Sendable {
    private struct State {
      var refuseFirst = false
      var dropping = false
      var connections: [NWConnection] = []
      var sent = 0
      var received = 0
      var dropped = 0
    }
    private let state = Mutex(State())
    private let queue = DispatchQueue(label: "test.linked.route")
    private let listener: NWListener
    private let target: NWEndpoint.Port
    private let delay: Int

    init(target: String, rtt: Int, refuseFirst: Bool = false) throws {
      let parts = target.split(separator: ":")
      guard parts.count == 2, parts[0] == "127.0.0.1", let port = UInt16(parts[1]),
        let upstream = NWEndpoint.Port(rawValue: port)
      else { throw RecoveryError.address }
      self.target = upstream
      delay = rtt / 2
      let params = NWParameters.tcp
      params.requiredInterfaceType = .loopback
      listener = try NWListener(using: params)
      state.withLock { $0.refuseFirst = refuseFirst }
      listener.newConnectionHandler = { [weak self] phone in
        self?.accept(phone)
      }
      listener.start(queue: queue)
    }

    func address() async throws -> String {
      try await awaitRecoveryCondition { (self.listener.port?.rawValue ?? 0) > 0 }
      return "127.0.0.1:\(try #require(listener.port).rawValue)"
    }

    private func accept(_ phone: NWConnection) {
      let server = NWConnection(host: "127.0.0.1", port: target, using: .tcp)
      let refuse = state.withLock { state in
        state.connections += [phone, server]
        defer { state.refuseFirst = false }
        return state.refuseFirst
      }
      phone.start(queue: queue)
      // Hold the first bytes for one RTT to account for the TCP handshake on loopback.
      queue.asyncAfter(deadline: .now() + .milliseconds(2 * delay)) { [self] in
        if refuse {
          phone.cancel()
          return
        }
        server.start(queue: queue)
        forward(phone, to: server, outbound: true)
        forward(server, to: phone, outbound: false)
      }
    }

    private func forward(_ input: NWConnection, to output: NWConnection, outbound: Bool) {
      input.receive(minimumIncompleteLength: 1, maximumLength: 65536) {
        [weak self] data, _, done, error in
        guard let self else { return }
        self.queue.asyncAfter(deadline: .now() + .milliseconds(self.delay)) {
          if let data, !data.isEmpty {
            let pass = self.state.withLock { state in
              if state.dropping {
                state.dropped += data.count
                return false
              }
              if outbound { state.sent += data.count } else { state.received += data.count }
              return true
            }
            if pass {
              output.send(
                content: data,
                completion: .contentProcessed { failure in
                  if failure != nil { input.cancel() }
                })
            }
          }
          if done || error != nil {
            output.cancel()
            input.cancel()
          }
        }
        if !done && error == nil { self.forward(input, to: output, outbound: outbound) }
      }
    }

    var bytes: (sent: Int, received: Int, dropped: Int) {
      state.withLock { ($0.sent, $0.received, $0.dropped) }
    }

    func lose() {
      state.withLock { $0.dropping = true }
      listener.cancel()
    }

    func stop() {
      listener.cancel()
      let connections = state.withLock { $0.connections }
      for connection in connections { connection.cancel() }
    }
  }

  enum RecoveryError: Error { case address, timeout, gateway }

  func awaitRecoveryCondition(
    isolation: isolated (any Actor)? = #isolation, isReady: () throws -> Bool
  ) async throws {
    let end = ContinuousClock.now + .seconds(12)
    while try !isReady() {
      guard ContinuousClock.now < end else { throw RecoveryError.timeout }
      try await Task.sleep(for: .milliseconds(5))
    }
  }
#endif
