import Foundation
import NessaNative
import Testing

@testable import NessaFeatures

@Test func linkedProductReadsTheCurrentCloudAccountAtEachOpen() async throws {
  let locations = LinkedDesktopLocations(root: FileManager.default.temporaryDirectory)
  let account = MockNessaCloudAccount()
  let products = NativeLinkedProducts(locations: locations, cloud: account)
  #expect(await products.cloudSignedIn())
  try await account.signOut()
  #expect(await !products.cloudSignedIn())
  try await account.signIn(deviceName: "Phone")
  #expect(await products.cloudSignedIn())
  let local = NativeLinkedProducts(locations: locations, cloud: nil)
  #expect(await !local.cloudSignedIn())
}

private final class ClosedLink: NativeProductFailure, @unchecked Sendable {
  let result: NativeConnectionOutcome
  init(_ result: NativeConnectionOutcome) {
    self.result = result
    super.init(noHandle: .init())
  }
  required init(unsafeFromHandle handle: UInt64) { fatalError("fixture cannot be lowered") }
  override func kind() -> NativeProductFailureKind { .closed }
  override func outcome() -> NativeConnectionOutcome? { result }
}

@Test func linkedRecoveryUsesTheOriginalCloseAndNeverRetriesDelivery() {
  for outcome in [NativeConnectionOutcome.retryable, .terminalRevoke, .terminalProtocol, .terminalShutdown] {
    let closed = ClosedLink(outcome)
    let link = NativeProductLinkFailure(underlying: NativeProductCallError.Product(failure: closed))
    let wrapped = GatewayProductConnectionFailure(underlying: link, cleanup: NessaGatewayError.disconnected)
    #expect(ConnectionRecovery.retryable(link) == (outcome == .retryable))
    #expect(ConnectionRecovery.retryable(wrapped) == (outcome == .retryable))
    let delivery = NativeProductDeliveryFailure(id: 1, kind: .uncertain, failure: closed)
    #expect(!ConnectionRecovery.retryable(NativeProductLinkFailure(underlying: delivery)))
  }
}

private actor RouteOpener: LinkedProductOpening {
  let exchanges = [ProductExchangeFixture(), ProductExchangeFixture(), ProductExchangeFixture()]
  private(set) var opened: [UUID] = []
  func open(_ desktop: LinkedDesktop, instance: String) async throws -> any GatewayProductExchange {
    guard opened.count < exchanges.count else { throw NessaGatewayError.invalidFrame }
    let exchange = exchanges[opened.count]
    opened.append(desktop.id)
    return exchange
  }
}

@Test @MainActor
func linkedInboxReopensTheSameDesktopTwiceOnRetryableNativeClose() async throws {
  let products = RouteOpener()
  let mac = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "gateway", address: "127.0.0.1:9000",
    receiver: "phone", linkedAtMs: 1, relay: "127.0.0.1:9001", nativeKey: "gateway")
  let client = NessaGatewayClient()
  let model = MessagesViewModel(
    service: MessagingService(repository: client),
    credentials: InMemoryCredentialStore(), preferences: InMemoryChatPreferences(),
    recovery: ConnectionRecovery(waiting: SystemRecoveryWait()))
  await model.connectLinked(mac, instance: "phone", products: products)
  try #require(model.connected)
  for exchange in products.exchanges.prefix(2) {
    let revision = model.connectionRevision
    let watch = Task { await model.watchInbox() }
    defer { watch.cancel() }
    let close = NativeProductCallError.Product(failure: ClosedLink(.retryable))
    try await exchange.interruptFeed(NativeProductLinkFailure(underlying: close))
    let end = ContinuousClock.now + .seconds(3)
    while !model.connected || model.reconnecting || model.connectionRevision == revision {
      guard ContinuousClock.now < end else { throw NessaGatewayError.timeout }
      try await Task.sleep(for: .milliseconds(5))
    }
    #expect(await exchange.closeCount() == 1)
  }
  #expect(await products.opened == [mac.id, mac.id, mac.id])
  #expect(try await client.list().complete)
  await model.suspendConnection()
}

@Test func linkedPathChangesIgnoreInitialAndDuplicateSamples() {
  var samples = LinkedPathChanges<String>()
  let paths = ["wifi", "wifi", "cellular", "offline", "offline", "wifi"]
  let changes = paths.map { samples.changed(to: $0) }
  #expect(changes == [false, false, true, true, false, true])
}
