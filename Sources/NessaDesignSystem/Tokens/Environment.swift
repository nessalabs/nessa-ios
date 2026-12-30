import SwiftUI

// What a layout tells everything inside it, whichever layer reads it.

private struct NessaInSystemBarKey: EnvironmentKey {
  static let defaultValue = false
}

private struct NessaScreenInsetsKey: EnvironmentKey {
  static let defaultValue = EdgeInsets()
}

extension EnvironmentValues {
  /// Whether a button stands in the system's bar, whose glass is then its ground.
  public var nessaInSystemBar: Bool {
    get { self[NessaInSystemBarKey.self] }
    set { self[NessaInSystemBarKey.self] = newValue }
  }

  /// The screen's real safe-area insets, for chrome drawn inside a container that ignores them.
  public var nessaScreenInsets: EdgeInsets {
    get { self[NessaScreenInsetsKey.self] }
    set { self[NessaScreenInsetsKey.self] = newValue }
  }
}
