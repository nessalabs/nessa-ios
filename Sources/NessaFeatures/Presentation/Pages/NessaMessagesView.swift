import SwiftUI

/// Public entry point for Nessa's root navigation and connection presentation.
/// Delegates state, lifecycle, and shell selection to ``AppCoordinator``.
public struct NessaMessagesView: View {
  private let dependencies: NessaDependencies

  public init(dependencies: NessaDependencies) {
    self.dependencies = dependencies
  }

  public var body: some View {
    AppCoordinator(dependencies: dependencies)
  }
}
