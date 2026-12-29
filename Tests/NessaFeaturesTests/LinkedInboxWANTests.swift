#if os(macOS)
  import Foundation
  import Testing

  @testable import NessaFeatures

  private struct GatewaySeed: Decodable {
    let receiver: String
    let conversation: String
    let empty: String
  }

  private actor MeasuredWait: RecoveryWaiting {
    private(set) var waits: [Duration] = []

    func wait(for duration: Duration) async throws {
      waits.append(duration)
      try await SystemRecoveryWait().wait(for: duration)
    }
  }

  private actor MeasuredProducts: LinkedProductOpening {
    let native: NativeLinkedProducts
    let direct: String
    let relay: String
    private(set) var attempts: [ContinuousClock.Instant] = []

    init(native: NativeLinkedProducts, direct: String, relay: String) {
      self.native = native
      self.direct = direct
      self.relay = relay
    }

    func open(_ desktop: LinkedDesktop, instance: String) async throws -> any GatewayProductExchange
    {
      attempts.append(.now)
      return try await native.open(
        desktop.updating(address: direct, relay: relay), instance: instance)
    }
  }

  private func milliseconds(_ start: ContinuousClock.Instant, _ end: ContinuousClock.Instant) -> Int
  {
    let elapsed = (end - start).components
    return Int(elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000)
  }

  private enum RecoveryBudget: Int {
    case normal = 3000
    case degraded = 4000

    init(rtt: Int, refuseFirst: Bool) {
      self = refuseFirst || rtt > 120 ? .degraded : .normal
    }

    func accepts(milliseconds: Int) -> Bool {
      milliseconds < rawValue
    }
  }

  @Test func linkedRecoveryBudgetBoundaries() {
    for rtt in [0, 40, 80, 120] {
      let budget = RecoveryBudget(rtt: rtt, refuseFirst: false)
      #expect(budget.accepts(milliseconds: 2999))
      #expect(!budget.accepts(milliseconds: 3000))
    }
    for budget in [
      RecoveryBudget(rtt: 122, refuseFirst: false),
      RecoveryBudget(rtt: 200, refuseFirst: false),
      RecoveryBudget(rtt: 80, refuseFirst: true),
    ] {
      #expect(budget.accepts(milliseconds: 3999))
      #expect(!budget.accepts(milliseconds: 4000))
    }
  }

  private let gatewayPath = ProcessInfo.processInfo.environment["NESSA_WAN_GATEWAY"]

  @Test(.enabled(if: gatewayPath != nil), .timeLimit(.minutes(1)))
  @MainActor func linkedInboxWAN() async throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try files.createDirectory(
      at: root, withIntermediateDirectories: false,
      attributes: [.posixPermissions: 0o700])
    defer { try? files.removeItem(at: root) }
    let gateway = root.appendingPathComponent("gateway")
    let phone = root.appendingPathComponent("phone")
    let child = Process()
    child.executableURL = URL(fileURLWithPath: try #require(gatewayPath))
    child.arguments = [
      "--exact", "composition::read_only_online_tests::fixtures::gateway::gateway_child",
      "--nocapture",
    ]
    child.environment = [
      "NESSA_ONLINE_GATEWAY": gateway.path, "NESSA_ONLINE_GATE": "paired-product",
      "NESSA_ONLINE_RELAY": "here",
    ]
    let input = Pipe()
    child.standardInput = input
    let log = root.appendingPathComponent("ready")
    try Data().write(to: log)
    let output = try FileHandle(forWritingTo: log)
    defer { try? output.close() }
    child.standardOutput = output
    try child.run()
    defer {
      if child.isRunning { child.terminate() }
      child.waitUntilExit()
    }
    func waitFor(_ marker: String) async throws {
      try await awaitRecoveryCondition {
        guard child.isRunning else { throw RecoveryError.gateway }
        return try String(contentsOf: log, encoding: .utf8).contains(marker)
      }
    }
    func read(_ name: String) throws -> String {
      try String(contentsOf: gateway.appendingPathComponent(name), encoding: .utf8)
    }
    try await waitFor("ONLINE_INVITATION")
    let locations = LinkedDesktopLocations(root: phone)
    let linking = DesktopLinking(
      finder: BonjourGatewayFinder(),
      store: LinkedDesktopsFileStore(root: phone), locations: locations,
      sessions: NativeRetainedSessionFactory(), statusSeconds: 0.1, approvalSeconds: 10)
    let address = try read("native-address")
    let desktop = try await linking.link(
      code: read("invitation"),
      with: FoundGateway(name: "Local", gateway: "local", address: address)
    ) { phase in
      if case .approving = phase { input.fileHandleForWriting.write(Data("claimed\n".utf8)) }
    }
    try await waitFor("ONLINE_READY")
    let seed = try JSONDecoder().decode(GatewaySeed.self, from: Data(read("setup.json").utf8))
    try #require(desktop.receiver == seed.receiver)
    let expected = Set([seed.conversation, seed.empty])
    let environment = ProcessInfo.processInfo.environment
    let rtt = try #require(Int(environment["NESSA_WAN_RTT"] ?? "80"))
    try #require((0...1000).contains(rtt) && rtt.isMultiple(of: 2))
    let refuse = environment["NESSA_WAN_FAIL_FIRST"] == "1"
    let budget = RecoveryBudget(rtt: rtt, refuseFirst: refuse)
    let direct = try RecoveryRoute(target: address, rtt: 0)
    defer { direct.stop() }
    let relay = try RecoveryRoute(target: read("relay-address"), rtt: rtt, refuseFirst: refuse)
    defer { relay.stop() }
    let measured = try await MeasuredProducts(
      native: NativeLinkedProducts(locations: locations, cloud: MockNessaCloudAccount()),
      direct: direct.address(), relay: relay.address())
    let products = LinkedDesktopProducts(linking: linking, native: measured)
    let client = NessaGatewayClient()
    let waiting = MeasuredWait()
    let model = MessagesViewModel(
      service: MessagingService(repository: client),
      credentials: InMemoryCredentialStore(), preferences: InMemoryChatPreferences(),
      recovery: ConnectionRecovery(waiting: waiting),
      phoneChat: PhoneProductChat(root: root.appendingPathComponent("outbox"), transport: client))
    await model.connectLinked(desktop, instance: "mobile", products: products)
    guard model.connected else {
      await model.suspendConnection()
      throw RecoveryError.gateway
    }
    let revision = model.connectionRevision
    let watch = Task { await model.watchInbox() }
    defer { watch.cancel() }
    try await Task.sleep(for: .milliseconds(250))
    let before = try await client.list()
    try #require(before.complete && Set(before.conversations.map(\.id)) == expected)
    try #require(direct.bytes.sent > 0 && direct.bytes.received > 0)
    try #require(relay.bytes.sent == 0 && relay.bytes.received == 0)
    let lost = ContinuousClock.now
    direct.lose()
    do {
      try await awaitRecoveryCondition {
        model.connected && !model.reconnecting && model.connectionRevision != revision
      }
      let ready = ContinuousClock.now
      let initial = relay.bytes
      let after = try await client.list()
      let read = ContinuousClock.now
      try #require(after.complete && Set(after.conversations.map(\.id)) == expected)
      try #require(relay.bytes.sent > initial.sent && relay.bytes.received > initial.received)
      try #require(direct.bytes.dropped > 0)
      let attempts = await measured.attempts.filter { $0 >= lost }
      let first = try #require(attempts.first)
      let waits = await waiting.waits
      if refuse {
        try #require(attempts.count >= 2 && waits.first == .milliseconds(500))
      }
      let total = milliseconds(lost, read)
      print(
        "ios_wan_ms rtt=\(rtt) fail_first=\(refuse) redial=\(milliseconds(lost, first)) ready=\(milliseconds(lost, ready)) read=\(total) attempts=\(attempts.count) waits=\(waits.count) budget_ms=\(budget.rawValue)"
      )
      #expect(
        budget.accepts(milliseconds: total),
        "Recovery took \(total) ms at \(rtt) ms RTT (fail_first=\(refuse)), expected under \(budget.rawValue) ms"
      )
    } catch {
      print(
        "Recovery failed: \(model.error ?? "unknown") attempts=\(await measured.attempts.count) direct=\(direct.bytes) relay=\(relay.bytes)"
      )
      await model.suspendConnection()
      throw error
    }
    await model.suspendConnection()
  }
#endif
