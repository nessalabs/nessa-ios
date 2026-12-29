import Foundation

/// Allocated by the application/composer before uploads or socket work begins.
public struct MessageCommandIdentity: Sendable, Equatable {
  public let requestID: String
  public let executionID: String
  /// Sent into the turn that is running, rather than to wait for its end. Settled once, as a
  /// retry and a lookup repeat the command that was sent.
  public let joins: Bool
  public init(
    requestID: String = UUID().uuidString.lowercased(),
    executionID: String = UUID().uuidString.lowercased(),
    joins: Bool = false
  ) {
    self.requestID = requestID
    self.executionID = executionID
    self.joins = joins
  }
  func joining(_ joins: Bool) -> MessageCommandIdentity {
    MessageCommandIdentity(requestID: requestID, executionID: executionID, joins: joins)
  }
}
