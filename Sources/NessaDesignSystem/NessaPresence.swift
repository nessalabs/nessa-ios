/// Whether a computer or an organization is reached, as a settings row's dot shows it.
public enum NessaPresence: Equatable, Sendable {
  case connected
  case reconnecting
  case disconnected
  case error
}
