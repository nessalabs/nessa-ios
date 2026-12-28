/// What became of an answer the person gave to a waiting review.
public enum DecisionAnswer: Equatable, Sendable {
  /// The gateway has it, or the review no longer waits.
  case taken
  /// It did not get through, in plain words. The review still waits.
  case failed(String)

  public static let notConnected = "Nessa isn’t connected, so your answer wasn’t sent."
}
