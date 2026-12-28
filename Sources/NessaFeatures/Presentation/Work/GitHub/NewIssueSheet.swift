import NessaDesignSystem
import SwiftUI

/// Writing a new issue. What was written stays until GitHub has it.
struct NewIssueSheet: View {
  let create: (String, String) async throws -> Void
  @State private var title = ""
  @State private var text = ""
  @State private var creating = false
  @State private var failure: String?
  @FocusState private var titleFocused: Bool
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: NessaSpacing.sm) {
          TextField("Title", text: $title, axis: .vertical)
            .font(WorkStyle.heading)
            .focused($titleFocused)
          TextField("What should change?", text: $text, axis: .vertical)
            .font(WorkStyle.body)
            .frame(minHeight: GitHubStyle.writingHeight, alignment: .topLeading)
          if let failure {
            Text(failure).font(WorkStyle.rowDetail).foregroundStyle(WorkStyle.removedInk)
          }
        }
        .foregroundStyle(WorkStyle.ink)
        .padding(WorkStyle.horizontal)
      }
      .scrollDismissesKeyboard(.interactively)
      .background(NessaColor.background)
      .navigationTitle("New issue")
      .nessaInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Create") { Task { await send() } }.disabled(name.isEmpty || creating)
        }
      }
    }
    .interactiveDismissDisabled(!name.isEmpty || !text.isEmpty)
    .preferredColorScheme(.dark)
    .onAppear { titleFocused = true }
  }

  private var name: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

  private func send() async {
    creating = true
    failure = nil
    defer { creating = false }
    do {
      try await create(name, text.trimmingCharacters(in: .whitespacesAndNewlines))
      dismiss()
    } catch { failure = GitHubCopy.reason(error) }
  }
}
