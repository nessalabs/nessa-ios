import NessaDesignSystem
import SwiftUI

/// One artifact, shown whole.
struct ArtifactScreen: View {
  let context: WorkContext
  let id: String

  var body: some View {
    WorkScreen(title: "Artifact") {
      WorkNotice("Still being built")
    }
  }
}
