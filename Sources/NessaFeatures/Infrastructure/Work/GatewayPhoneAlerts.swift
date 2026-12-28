import Foundation

/// The gateway's `phoneAlerts.*`.
struct GatewayPhoneAlerts: PhoneAlertsGateway {
  let client: NessaGatewayClient

  func tell(_ wish: AlertWish) async throws {
    let requestId = UUID().uuidString.lowercased()
    switch wish {
    case .nothing:
      let _: Done = try await client.workRequest(
        "phoneAlerts.remove", params: Remove(requestId: requestId))
    case .alerts(let address, let kinds):
      let _: Done = try await client.workRequest(
        "phoneAlerts.set",
        params: Set(
          requestId: requestId, deviceToken: address.token,
          environment: address.environment.rawValue, kinds: kinds.map(\.rawValue).sorted()))
    }
  }

  private struct Remove: Encodable { let requestId: String }
  private struct Set: Encodable {
    let requestId, deviceToken, environment: String
    let kinds: [String]
  }
  private struct Done: Decodable {}
}
