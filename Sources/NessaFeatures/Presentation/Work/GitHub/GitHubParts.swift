import NessaDesignSystem
import SwiftUI

/// What an issue or pull request says: its opening, and the rest once asked for.
struct GitHubBody: View {
  let text: String
  /// The text ends before its end.
  var cut = false
  @State private var whole = false

  var body: some View {
    let blocks = MarkdownBlocks.parse(GitHubText.readable(text))
    if !blocks.isEmpty {
      VStack(alignment: .leading, spacing: NessaDocumentStyle.blockSpacing) {
        ForEach(whole ? blocks : Array(blocks.prefix(GitHubStyle.openingBlocks))) { block in
          MarkdownBlockView(block: block, editorial: true, isFirst: block.id == 0)
        }
        if !whole, blocks.count > GitHubStyle.openingBlocks {
          Button("Show all") { whole = true }
            .font(WorkStyle.rowTitle)
            .foregroundStyle(WorkStyle.quietInk)
            .frame(minHeight: GitHubStyle.lineHeight)
            .buttonStyle(.nessaPress)
        } else if cut {
          GitHubNote(GitHubCopy.cut)
        }
      }
      .font(NessaDocumentStyle.body)
      .frame(maxWidth: .infinity, alignment: .leading)
      .textSelection(.enabled)
    }
  }
}

/// A quiet line under what isn't all here.
struct GitHubNote: View {
  let text: String
  init(_ text: String) { self.text = text }

  var body: some View {
    Text(text)
      .font(WorkStyle.group)
      .foregroundStyle(WorkStyle.faintInk)
      .frame(minHeight: GitHubStyle.lineHeight)
  }
}

/// A named group on an issue's or pull request's page.
struct GitHubSection<Content: View>: View {
  let title: String
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title)
        .font(WorkStyle.group)
        .foregroundStyle(WorkStyle.faintInk)
        .accessibilityAddTraits(.isHeader)
      content
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// One line of such a group: a mark, some words, and a quiet end.
struct GitHubLine<End: View>: View {
  let icon: NessaIconName
  let ink: Color
  let text: String
  @ViewBuilder let end: End
  @Environment(\.dynamicTypeSize) private var textSize

  var body: some View {
    HStack(spacing: GitHubStyle.lineGap) {
      NessaIcon(icon, size: GitHubStyle.lineIcon).foregroundStyle(ink)
      Text(text)
        .foregroundStyle(WorkStyle.ink)
        .lineLimit(textSize.isAccessibilitySize ? 2 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
      end.foregroundStyle(WorkStyle.faintInk)
    }
    .font(WorkStyle.body)
    .frame(minHeight: GitHubStyle.lineHeight)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }
}

/// What couldn't be read, among things that could. A tap reads it again.
struct GitHubRetryLine: View {
  let reason: String
  let retry: () async -> Void

  var body: some View {
    Button { Task { await retry() } } label: {
      GitHubLine(icon: .reload, ink: WorkStyle.quietInk, text: reason) { EmptyView() }
    }
    .buttonStyle(.nessaPress)
    .accessibilityHint("Tries again")
  }
}

/// A pull request's checks: the ones that need looking at, then the ones that passed, folded
/// into one line while there are many.
struct GitHubChecks: View {
  let checks: [GitHubCheck]
  @State private var allShown = false
  @Environment(\.openURL) private var openURL
  /// More passed checks than this are one line until opened.
  private static let few = 4

  var body: some View {
    let (open, passed) = checks.byNeed
    GitHubSection(title: "Checks") {
      lines(open)
      if passed.count <= Self.few || allShown {
        lines(passed)
      } else {
        Button { allShown = true } label: {
          GitHubLine(icon: .check, ink: WorkStyle.addedInk, text: "\(passed.count) passed") {
            NessaIcon(.chevronDown, size: GitHubStyle.disclosure)
          }
        }
        .buttonStyle(.nessaPress)
      }
    }
  }

  private func lines(_ checks: [GitHubCheck]) -> some View {
    ForEach(Array(checks.enumerated()), id: \.offset) { _, check in
      Button { if let url = check.url { openURL(url) } } label: {
        GitHubLine(icon: check.state.icon, ink: check.state.ink, text: check.name) {
          Text(check.seconds.map(GitHubText.duration) ?? "").font(WorkStyle.rowDetail)
        }
      }
      .buttonStyle(.nessaPress)
      .allowsHitTesting(check.url != nil)
      .accessibilityValue(check.state.word)
      .accessibilityRemoveTraits(check.url == nil ? .isButton : [])
    }
  }
}

extension GitHubCheck.State {
  var icon: NessaIconName {
    switch self {
    case .pass: .check
    case .fail: .close
    case .pending: .reload
    }
  }
  @MainActor var ink: Color {
    switch self {
    case .pass: WorkStyle.addedInk
    case .fail: WorkStyle.removedInk
    case .pending: NessaColor.warning
    }
  }
  var word: String {
    switch self {
    case .pass: "Passed"
    case .fail: "Failed"
    case .pending: "Running"
    }
  }
}

/// Who reviewed a pull request and what they decided; a tap shows what they wrote.
struct GitHubReviews: View {
  let reviewers: [GitHubReviewer]
  /// Older reviews were left out.
  let cut: Bool
  @State private var opened: Set<String> = []
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    GitHubSection(title: "Reviews") {
      ForEach(reviewers) { reviewer in
        let open = opened.contains(reviewer.id)
        Button {
          withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
            if open { opened.remove(reviewer.id) } else { opened.insert(reviewer.id) }
          }
        } label: {
          GitHubLine(icon: reviewer.verdict.icon, ink: reviewer.verdict.ink, text: reviewer.line) {
            NessaIcon(.chevronRight, size: GitHubStyle.disclosure)
              .rotationEffect(.degrees(open ? 90 : 0))
              .opacity(reviewer.body.isEmpty ? 0 : 1)
          }
        }
        .buttonStyle(.nessaPress)
        .allowsHitTesting(!reviewer.body.isEmpty)
        .accessibilityRemoveTraits(reviewer.body.isEmpty ? .isButton : [])
        if open {
          GitHubBody(text: reviewer.body, cut: reviewer.cut)
            .padding(.leading, GitHubStyle.lineIcon + GitHubStyle.lineGap)
            .padding(.bottom, NessaSpacing.sm)
            .transition(.opacity)
        }
      }
      if cut { GitHubNote("Older reviews are on GitHub.") }
    }
  }
}

extension GitHubReview.Verdict {
  var icon: NessaIconName {
    switch self {
    case .approved: .check
    case .changes: .diff
    case .commented: .chat
    }
  }
  @MainActor var ink: Color {
    switch self {
    case .approved: WorkStyle.addedInk
    case .changes: WorkStyle.removedInk
    case .commented: WorkStyle.quietInk
    }
  }
}
