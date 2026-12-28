import NessaDesignSystem
import SwiftUI

/// One issue and its comments.
struct IssueScreen: View {
  let context: WorkContext
  let item: GitHubItem
  let project: String?
  @State private var text: Loaded<String> = .loading
  @State private var comments: GitHubCommentsModel
  @State private var reply: MessageReply?
  @State private var attachments: [DraftAttachment] = []
  @State private var dictation: DictationViewModel
  @Environment(\.openURL) private var openURL

  init(context: WorkContext, item: GitHubItem, project: String?) {
    self.context = context
    self.item = item
    self.project = project
    _comments = State(
      initialValue: GitHubCommentsModel(port: context.work.github, item: item))
    _dictation = State(initialValue: context.makeDictation())
  }

  /// As the list that led here said it.
  private var issue: GitHubIssue? {
    GitHubReads.shared.issues[GitHubReads.Key(gateway: context.gateway, item: item)]
  }

  var body: some View {
    WorkScreen(title: "Issue", detail: item.repository, actions: actions) {
      LoadedView(state: text, retry: { Task { await read() } }) { text in
        ScrollView {
          VStack(alignment: .leading, spacing: GitHubStyle.sectionGap) {
            heading
            GitHubBody(text: text)
            GitHubComments(model: comments)
          }
          .padding(.horizontal, MessagesStyle.horizontal)
          .padding(.top, NessaSpacing.xs)
          .padding(.bottom, NessaSpacing.lg)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await read() }
        .messagesScrollEdges()
      }
    } foot: {
      if text.value != nil { box }
    }
    .alert(
      "Not sent",
      isPresented: Binding(
        get: { comments.failure != nil }, set: { if !$0 { comments.failure = nil } })
    ) {
      Button("OK") {}
    } message: {
      Text(comments.failure ?? "")
    }
    .task(id: context.store.connected) { await read() }
  }

  private var heading: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      Text(issue?.title ?? "#\(String(item.number))")
        .font(GitHubStyle.title)
        .foregroundStyle(WorkStyle.ink)
        .accessibilityAddTraits(.isHeader)
      if let issue {
        Text(
          (["#\(item.number) by \(GitHubText.person(issue.author))"] + issue.labels
            + (issue.open ? [] : ["closed"])).joined(separator: ", ")
        )
        .font(WorkStyle.rowDetail)
        .foregroundStyle(WorkStyle.quietInk)
      }
    }
    .textSelection(.enabled)
  }

  private var box: some View {
    @Bindable var comments = comments
    return MessageComposer(
      draft: $comments.draft, reply: $reply, attachments: $attachments, recipient: "GitHub",
      dictation: dictation, sending: comments.sending, connected: context.store.connected,
      attachmentPolicy: context.store.attachmentPolicy, placeholder: "Add a comment",
      endsEditingOnSend: true
    ) { Task { await comments.send() } }
  }

  private var actions: [WorkAction] {
    var actions: [WorkAction] = []
    if project != nil {
      actions.append(
        WorkAction("Start a chat about this", icon: .compose) {
          context.open(
            .newChat(
              project: project,
              draft: GitHubText.question("", about: item, pull: false, title: issue?.title)))
        })
    }
    if let url = issue?.url { actions.append(WorkAction("Open on GitHub", icon: .link) { openURL(url) }) }
    return actions
  }

  private func read() async {
    async let said: Void = comments.load()
    do {
      guard let port = context.work.github else { throw WorkRefusal.notOffered }
      text = .ready(try await port.description(of: item))
    } catch {
      if !Task.isCancelled, text.value == nil { text = .failed(GitHubCopy.reason(error)) }
    }
    await said
  }
}
