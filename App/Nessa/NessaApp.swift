import NessaFeatures
import SwiftUI

@main
struct NessaApp: App {
  @UIApplicationDelegateAdaptor private var delegate: NessaAppDelegate
  private let dependencies = NessaDependencies.configured()
  var body: some Scene {
    WindowGroup {
      NessaMessagesView(dependencies: dependencies)
        .task { await NessaDependencies.verifyNativePackageIfRequested() }
    }
  }
}
