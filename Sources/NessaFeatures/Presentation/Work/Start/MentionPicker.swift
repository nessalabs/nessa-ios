import NessaDesignSystem
import SwiftUI

/// Finds a file, an issue or a pull request of a project to name in a message.
struct MentionPicker: View {
  let project: String
  let files: (any ProjectFilesGateway)?
  let github: (any GitHubGateway)?
  let onPick: (WorkMention) -> Void
  @State private var words = ""
  @State private var feed: GitHubFeed?
  @State private var found: [WorkMention] = []
  /// The words `found` answers; anything else is still being looked for.
  @State private var answered: String?
  @State private var reading = true
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let trimmed = words.trimmingCharacters(in: .whitespaces)
    let named = feed.map { WorkMention.items(in: $0, matching: trimmed) } ?? []
    let all = named + (trimmed.isEmpty ? [] : found)
    NavigationStack {
      Group {
        if all.isEmpty {
          if reading || (!trimmed.isEmpty && answered != trimmed) {
            ProgressView().tint(WorkStyle.quietInk).nessaEntrance(delay: NessaMotion.slow)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
          } else {
            WorkNotice(trimmed.isEmpty ? "Search for a file to mention." : "Nothing found.")
          }
        } else {
          ScrollView {
            LazyVStack(spacing: 0) {
              ForEach(WorkMention.Kind.allCases, id: \.self) { kind in
                let group = all.filter { $0.kind == kind }
                if !group.isEmpty {
                  WorkGroupTitle(kind.groupTitle)
                  ForEach(group) { item in row(item) }
                }
              }
            }
            .padding(.horizontal, NessaSpacing.xs)
          }
          .scrollDismissesKeyboard(.interactively)
          .messagesScrollEdges()
        }
      }
      .background(NessaColor.background)
      .searchable(text: $words, prompt: "Files, issues and pull requests")
      .autocorrectionDisabled()
      #if os(iOS)
        .textInputAutocapitalization(.never)
      #endif
      .navigationTitle("Mention")
      .nessaInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      }
    }
    .presentationDetents([.medium, .large])
    .task {
      if let github, let name = try? await files?.repository(of: project).name {
        feed = try? await github.feed(of: name)
      }
      reading = false
    }
    .task(id: trimmed) { await search(trimmed) }
  }

  private func row(_ item: WorkMention) -> some View {
    Button {
      onPick(item)
      dismiss()
    } label: {
      WorkRow(item.title, detail: item.detail) {
        NessaIcon(item.kind.icon, size: WorkStyle.rowIcon)
      }
    }
    .buttonStyle(.nessaPress)
  }

  private func search(_ words: String) async {
    guard !words.isEmpty, let files else {
      answered = words
      return
    }
    // One search for a word being typed, not one for each letter.
    try? await Task.sleep(for: .milliseconds(200))
    guard !Task.isCancelled else { return }
    let matches = (try? await files.search(words, in: project))?.matches ?? []
    guard !Task.isCancelled else { return }
    found = WorkMention.files(in: matches)
    answered = words
  }
}

extension WorkMention.Kind {
  fileprivate var groupTitle: String {
    switch self {
    case .pull: "Pull requests"
    case .issue: "Issues"
    case .file: "Files"
    }
  }
  fileprivate var icon: NessaIconName {
    switch self {
    case .pull: .pull
    case .issue: .issue
    case .file: .file
    }
  }
}
