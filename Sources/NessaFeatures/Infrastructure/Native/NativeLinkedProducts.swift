import Foundation
import NessaNative

/// The paired Mac's product session: a native session on that Mac's
/// directory, holding the key and credential pairing issued, opens the product
/// child, and the exchange closes both.
struct NativeLinkedProducts: LinkedProductOpening {
  let locations: any LinkedDesktopLocating
  let cloud: (any NessaCloudAccountPort)?

  func cloudSignedIn() async -> Bool {
    if case .signedIn = try? await cloud?.current() { return true }
    return false
  }

  func open(_ desktop: LinkedDesktop, instance: String) async throws
    -> any GatewayProductExchange
  {
    let location = try await locations.prepare(id: desktop.id, address: desktop.address)
    let signedIn = await cloudSignedIn()
    return try await NativeRetainedExecutor.run {
      let worker = try await NativeSessionWorker.open(
        root: location.root, directory: location.directory,
        address: NativeRetainedSessionFactory.dialed(location.address),
        tunnel: desktop.tunnel, relay: desktop.relay, cloudSignedIn: signedIn)
      do {
        let product = try await worker.openProduct(instance: instance)
        return NativeGatewayProductExchange(parent: worker, product: product)
      } catch {
        try? await worker.close()
        throw error
      }
    }
  }
}
