import NessaDesignSystem
import SwiftUI

/// Single-file viewer rendering source lines via `CodeLinesView` with no forced dark override.
///
/// Renders `NessaEmptyPlace("Open a file")` when `values` is `nil` (e.g., on Duo before
/// a file is selected).
struct FileViewerScreen: View {
  let values: FileViewerValues?
  @Binding var code: CodeDocument?
  let actions: FileViewerActions

  var body: some View {
    if let values {
      NessaScreenFrame(
        values.name,
        detail: detailLine(for: values),
        back: actions.back
      ) {
        viewerBody(for: values)
      }
    } else {
      NessaEmptyPlace(
        icon: .file,
        title: "Open a file",
        subtitle: "Select a file from the project tree to inspect it."
      )
      .background(NessaColor.ground)
    }
  }

  @ViewBuilder
  private func viewerBody(for values: FileViewerValues) -> some View {
    if values.isLoading && code == nil {
      ProgressView()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else if let error = values.error {
      NessaEmptyPlace(
        icon: .file,
        title: "Couldn't open file",
        subtitle: error,
        actionTitle: "Try again",
        action: actions.retry
      )
    } else if values.isMissing {
      NessaEmptyPlace(
        icon: .file,
        title: "File not found",
        subtitle: values.path
      )
    } else if values.isBinary {
      NessaEmptyPlace(
        icon: .file,
        title: "Binary file",
        subtitle: "Text preview is unavailable for this file."
      )
    } else if let binding = Binding($code) {
      CodeLinesView(binding)
    } else {
      NessaEmptyPlace(
        icon: .file,
        title: "Empty file",
        subtitle: values.path
      )
    }
  }

  private func detailLine(for values: FileViewerValues) -> String? {
    var parts: [String] = []
    if let branch = values.branch, !branch.isEmpty {
      parts.append(branch)
    }
    if values.lineCount > 0 {
      parts.append("\(values.lineCount) lines")
    }
    return parts.isEmpty ? values.path : parts.joined(separator: " · ")
  }
}

// MARK: - Previews

#if DEBUG
#Preview("FileViewer — Empty Duo (Dark)") {
  FileViewerScreen(values: nil, code: .constant(nil), actions: FileViewerActions())
    .preferredColorScheme(.dark)
}

#Preview("FileViewer — Binary (Light)") {
  FileViewerScreen(
    values: FileViewerValues(path: "Assets/logo.png", branch: "main", isBinary: true),
    code: .constant(nil),
    actions: FileViewerActions(back: {})
  )
  .preferredColorScheme(.light)
}
#endif
