import Foundation

extension NessaGatewayClient {
  /// The work ports this connection carries. Each one says itself what the connected computer
  /// doesn't offer, by refusing with `WorkRefusal.notOffered`.
  nonisolated var work: ProjectWork {
    ProjectWork(
      changes: GatewayChanges(calls: self), files: GatewayProjectFiles(client: self),
      github: GatewayGitHub(client: self), artifacts: GatewayArtifacts(client: self),
      terminals: GatewayTerminals(client: self), browser: GatewayBrowser(client: self),
      handoffs: GatewayHandoffs(client: self), starting: GatewayWorkStarting(client: self),
      phoneAlerts: GatewayPhoneAlerts(client: self))
  }

  /// A request of the work ports: not sent where the session doesn't advertise it, and its
  /// refusal kept by its code.
  func workRequest<P: Encodable, R: Decodable>(_ method: String, params: P) async throws -> R {
    try requireOffered(method)
    do { return try await productRequest(method, params: params) } catch {
      throw Self.workFailure(error)
    }
  }

  /// The same for a request that makes something: `name` puts the request's id in it, and the
  /// same words asked again carry the same id.
  func workAction<P: Encodable, R: Decodable>(
    _ method: String, _ words: P, name: (inout P, String) -> Void
  ) async throws -> R {
    try requireOffered(method)
    do {
      return try await productAction(method, words: words) { id in
        var params = words
        name(&params, id)
        return params
      }
    } catch { throw Self.workFailure(error) }
  }

  private func requireOffered(_ method: String) throws {
    guard advertisedMethods.contains(method) else {
      try requireLiveConnection()
      throw WorkRefusal.notOffered
    }
  }

  private static func workFailure(_ error: any Error) -> any Error {
    if let refusal = error as? GatewayProductRejection { return WorkRefusal(code: refusal.code) }
    if error is DecodingError { return NessaGatewayError.invalidFrame }
    if NativeProductLinkFailure.kind(error) == .unadvertisedMethod { return WorkRefusal.notOffered }
    return error
  }
}
