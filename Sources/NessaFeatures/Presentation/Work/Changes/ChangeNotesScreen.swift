import NessaDesignSystem
import SwiftUI

/// The person’s unsent notes on a chat’s changes, to look over and send: to the chat that made
/// the changes or another of its project, and on the pull request when there is one.
struct ChangeNotesScreen: View {
  private let context: WorkContext
  private let chat: String
  @State private var review: ChangeReview
  @State private var target: String
  @State private var pull: GitHubPull?
  @State private var alsoOnPull = false
  @State private var failure: String?
  @Environment(\.dynamicTypeSize) private var textSize

  init(context: WorkContext, chat: String) {
    self.context = context
    self.chat = chat
    _review = State(
      initialValue: context.reviews.review(
        of: chat, on: context.gateway.rawValue, port: context.work.changes))
    _target = State(initialValue: chat)
  }

  private var notes: [ChangeNote] { review.notes.filter { !$0.isEmpty } }
  private var project: String? {
    context.store.conversations.first { $0.id == chat }?.channelId
  }
  private var others: [NessaConversation] {
    guard let project else { return [] }
    return Array(
      context.store.conversations(inChannel: project).filter { $0.id != chat }.prefix(8))
  }
  private var canSend: Bool {
    !review.sending && context.store.canSubmit(in: target)
      && !context.outgoing.isSending(in: target, entry: context.entry)
      && !(notes.isEmpty
        && review.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
  }

  var body: some View {
    WorkScreen(title: "Send to \(context.store.agentName(for: target))") {
      ScrollView {
        LazyVStack(alignment: .leading, spacing: NessaSpacing.xs) {
          ForEach(notes) { note in card(note) }
          choices
        }
        .padding(.horizontal, WorkStyle.horizontal)
        .padding(.vertical, NessaSpacing.xs)
      }
      .messagesScrollEdges()
      .scrollDismissesKeyboard(.interactively)
    } foot: {
      VStack(spacing: NessaSpacing.xs) {
        ConnectionStatusBanner(store: context.store)
        if let failure {
          Text(failure).font(WorkStyle.rowDetail).foregroundStyle(WorkStyle.removedInk)
            .multilineTextAlignment(.center)
        }
        ReviewMessageField(
          text: Bindable(review).words, dictation: context.makeDictation(), starts: notes.isEmpty)
        Button(ChangesCopy.send(notes.count)) { Task { await send() } }
          .buttonStyle(WorkButtonStyle(primary: true))
          .disabled(!canSend)
      }
      .workFoot()
    }
    .task { await findPull() }
  }

  private func card(_ note: ChangeNote) -> some View {
    Button {
      context.open(.changedFile(chat: chat, path: note.path))
    } label: {
      VStack(alignment: .leading, spacing: NessaSpacing.xs) {
        HStack(alignment: .firstTextBaseline, spacing: NessaSpacing.xs) {
          Text(note.path.split(separator: "/").last.map(String.init) ?? note.path)
            .font(WorkStyle.rowTitle).truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)
          Text(note.lines).font(WorkStyle.rowDetail).foregroundStyle(WorkStyle.faintInk)
        }
        .lineLimit(1)
        Text((note.quote.first ?? "").trimmingCharacters(in: .whitespaces))
          .font(ReviewStyle.quote).foregroundStyle(WorkStyle.quietInk).lineLimit(1)
        Text(note.text).font(ReviewStyle.noteText)
          .multilineTextAlignment(.leading)
          .fixedSize(horizontal: false, vertical: true)
      }
      .foregroundStyle(WorkStyle.ink)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, NessaSpacing.md)
      .padding(.vertical, NessaSpacing.sm)
      .background(
        WorkStyle.cardFill,
        in: RoundedRectangle(cornerRadius: WorkStyle.cardRadius, style: .continuous))
      .contentShape(Rectangle())
    }
    .buttonStyle(NessaPressStyle(scale: NessaMotion.enterScale))
    .contextMenu {
      Button("Remove note", systemImage: "trash", role: .destructive) { review.remove(note.id) }
    }
    .accessibilityAction(named: "Remove note") { review.remove(note.id) }
  }

  // MARK: Where it goes

  @ViewBuilder private var choices: some View {
    VStack(spacing: 0) {
      if !others.isEmpty {
        choice("Send to", target == chat ? "This chat" : context.store.chatName(target)) {
          Picker("Send to", selection: $target) {
            Text("This chat").tag(chat)
            ForEach(others) { Text(context.store.chatName($0.id)).tag($0.id) }
          }
        }
      }
      if let pull {
        let layout =
          textSize.isAccessibilitySize
          ? AnyLayout(VStackLayout(alignment: .leading, spacing: NessaSpacing.xs))
          : AnyLayout(HStackLayout(spacing: NessaSpacing.sm))
        layout {
          Text("Also on pull request \(String(pull.item.number))")
            .font(ReviewStyle.rowTitle).foregroundStyle(WorkStyle.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
          WorkTabs(
            "Also on pull request \(String(pull.item.number))", [(false, "No"), (true, "Yes")],
            selection: $alsoOnPull)
        }
        .padding(.leading, NessaSpacing.xs)
        .frame(minHeight: ReviewStyle.rowHeight)
      }
    }
    .padding(.top, NessaSpacing.xs)
    .disabled(review.sending)
  }

  private func choice<Options: View>(
    _ title: String, _ value: String, @ViewBuilder options: () -> Options
  ) -> some View {
    Menu(content: options) {
      HStack(spacing: NessaSpacing.sm) {
        Text(title).foregroundStyle(WorkStyle.ink)
          .frame(maxWidth: .infinity, alignment: .leading)
          .multilineTextAlignment(.leading)
        Text(value).foregroundStyle(WorkStyle.quietInk).lineLimit(1)
        NessaIcon(.chevronDown, size: ReviewStyle.markIcon).foregroundStyle(WorkStyle.faintInk)
      }
      .font(ReviewStyle.rowTitle)
      .padding(.horizontal, NessaSpacing.xs)
      .frame(minHeight: ReviewStyle.rowHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
  }

  /// The open pull request of the branch the changes are on. Without one nothing is offered.
  private func findPull() async {
    if review.list == nil { await review.refresh() }
    guard let github = context.work.github, let files = context.work.files, let project,
      let list = review.list, let branch = list.branch, let repository = list.repository,
      let name = try? await files.repository(of: project).name,
      let feed = try? await github.feed(of: name)
    else { return }
    let found = feed.pulls.first {
      $0.branch == branch && ($0.state == .open || $0.state == .draft)
    }
    guard let found else { return }
    // The list names the folder of the checkout, which in a worktree isn't the repository's name;
    // there the pull request has to hold one of the changed files. A chat may work in another
    // repository than its project's, on a branch of the same name.
    if found.item.repository.shortName != repository {
      let changed = Set(list.files.map(\.path))
      guard let files = try? await github.files(of: found.item, after: nil),
        files.part.items.contains(where: { changed.contains($0.path) })
      else { return }
    }
    pull = found
  }

  /// The pull request first: it can refuse, and then the notes are still here to send again. The
  /// chat shows for itself whether its message got through.
  private func send() async {
    guard canSend else { return }
    let draft = review.draft
    let message = draft.text
    failure = nil
    if alsoOnPull, let pull, let github = context.work.github {
      review.sending = true
      defer { review.sending = false }
      do { _ = try await github.comment(message, on: pull.item) } catch {
        failure = "This couldn’t be put on the pull request, so nothing was sent."
        return
      }
    }
    context.outgoing.send(
      message, attachments: [], reply: nil, to: target, entry: context.entry, store: context.store)
    review.sent(draft)
    // Whoever went on writing meanwhile stays with it.
    if review.draft.isEmpty { context.openChat(target) }
  }
}

/// The person's own words with the notes, typed or spoken.
private struct ReviewMessageField: View {
  @Binding var text: String
  let starts: Bool
  @State private var dictation: DictationViewModel
  /// What was typed before speaking began, which the spoken words follow.
  @State private var before = ""
  @FocusState private var focused: Bool

  init(text: Binding<String>, dictation: DictationViewModel, starts: Bool) {
    _text = text
    self.starts = starts
    _dictation = State(initialValue: dictation)
  }

  var body: some View {
    HStack(alignment: .bottom, spacing: NessaSpacing.xs) {
      TextField(starts ? "What should change?" : "Add a message", text: $text, axis: .vertical)
        .focused($focused)
        .disabled(dictation.active)
        .font(ReviewStyle.rowTitle)
        .lineLimit(1...6)
        .padding(.vertical, NessaSpacing.sm)
      Button {
        if !dictation.active { before = text }
        dictation.toggle()
      } label: {
        NessaIcon(dictation.active ? .stop : .wave)
          .foregroundStyle(dictation.active ? WorkStyle.removedInk : WorkStyle.quietInk)
          .frame(width: WorkStyle.fieldHeight, height: WorkStyle.fieldHeight)
          .contentShape(Rectangle())
      }
      .buttonStyle(.nessaPress)
      .disabled(dictation.state == .finishing)
      .accessibilityLabel(dictation.active ? "Stop dictation" : "Dictate message")
    }
    .padding(.leading, NessaSpacing.md)
    .foregroundStyle(WorkStyle.ink)
    .background(
      WorkStyle.fieldFill,
      in: RoundedRectangle(cornerRadius: ReviewStyle.messageRadius, style: .continuous)
    )
    .onAppear { if starts { focused = true } }
    .onDisappear { dictation.cancel() }
    .onChange(of: dictation.transcriptRevision) { _, _ in
      guard !dictation.transcript.isEmpty else { return }
      text = before.isEmpty ? dictation.transcript : before + " " + dictation.transcript
    }
    .alert(
      "Dictation",
      isPresented: Binding(
        get: { dictation.error != nil }, set: { if !$0 { dictation.error = nil } })
    ) {
      Button("OK") { dictation.error = nil }
    } message: {
      Text(dictation.error ?? "")
    }
  }
}
