import NessaDesignSystem
import SwiftUI

/// Starting a chat: its first message, and under it where it runs, who does it and what it may
/// do. A sheet over whatever is open. `writesAtOnce` brings the keyboard up with it, for a
/// screen tall enough to show the choices above it.
struct NewChatScreen: View {
  private let context: WorkContext
  private let draft: String?
  private let writesAtOnce: Bool
  private let onStarted: (GatewayItemID, NessaChannel?) -> Void
  /// The computer the chat runs on; the place's own until another is chosen.
  @State private var gateway: GatewayID
  @State private var model: NewChatModel
  @State private var composer = ComposerDraftViewModel()
  @State private var dictation: DictationViewModel
  @State private var sheet: Sheet?
  /// The message can go: something is written, and the computer takes it.
  @State private var ready = false
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private enum Sheet: String, Identifiable {
    case mention, branches
    var id: String { rawValue }
  }

  init(
    context: WorkContext, project: String?, draft: String?, writesAtOnce: Bool,
    onStarted: @escaping (GatewayItemID, NessaChannel?) -> Void
  ) {
    self.context = context
    self.draft = draft
    self.writesAtOnce = writesAtOnce
    self.onStarted = onStarted
    _gateway = State(initialValue: context.gateway)
    _model = State(
      initialValue: NewChatModel(
        store: context.store, starting: context.work.starting, project: project))
    _dictation = State(initialValue: context.makeDictation())
  }

  /// The chosen computer's own context.
  private var place: WorkContext {
    gateway == context.gateway ? context : context.on(gateway) ?? context
  }

  var body: some View {
    let choices = model.choices
    VStack(spacing: 0) {
      HStack(spacing: NessaSpacing.xs) {
        NessaScreenTitle("New chat").frame(maxWidth: .infinity, alignment: .leading)
        NessaIconButton(
          .close, variant: .filled, accessibilityLabel: "Close", action: context.close)
      }
      .padding(.horizontal, metrics.pageMargin)
      .padding(.vertical, NessaSpacing.sm)
      ScrollView {
        VStack(spacing: NessaSpacing.md) {
          message(choices)
          rows(choices)
            .padding(.horizontal, NessaSpacing.xs)
            .workStartBox()
            .padding(.horizontal, MessagesStyle.horizontal)
        }
        .padding(.bottom, NessaSpacing.md)
      }
      .scrollBounceBehavior(.basedOnSize)
      .nessaDragDismissesKeyboard()
      NessaMainButton("Start", action: start)
        .disabled(!ready)
        .padding(.horizontal, metrics.pageMargin)
        .padding(.vertical, NessaSpacing.sm)
    }
    .background(NessaColor.sheet)
    .onAppear(perform: takeUpDraft)
    .task(id: Reading(gateway: gateway, project: choices.project?.id)) {
      await model.readBranches()
    }
    .sheet(item: $sheet) { sheet in
      switch sheet {
      case .mention:
        MentionPicker(
          project: choices.project?.id ?? "", files: place.work.files, github: place.work.github
        ) { composer.text = $0.added(to: composer.text) }
      case .branches:
        BranchPicker(
          branches: choices.branches ?? WorkBranches(names: []), chosen: choices.base?.branch
        ) { model.pick(ownCopyOf: $0) }
      }
    }
  }

  private struct Reading: Hashable {
    let gateway: GatewayID
    let project: String?
  }

  private func rows(_ choices: WorkStartForm) -> some View {
    VStack(spacing: 0) {
      project(choices)
      computer
      branch(choices)
      if let agent = choices.agent {
        line
        AgentChoiceMenu(agents: choices.agents, agent: agent, model: choices.model) {
          model.pick(agent: $0, model: $1)
        }
      }
      if let freedom = choices.freedom {
        line
        FreedomChoiceMenu(choices: choices.freedoms, chosen: freedom) { model.pick($0) }
      }
    }
    .animation(reduceMotion ? nil : NessaMotion.standard(), value: model.branches)
    .sensoryFeedback(.selection, trigger: choices.start)
  }

  private var line: some View {
    Rectangle().fill(WorkStartStyle.line).frame(height: 1)
      .padding(.horizontal, NessaSpacing.xs)
  }

  private func project(_ choices: WorkStartForm) -> some View {
    Menu {
      ForEach(model.store.channels) { project in
        Button { move(to: project) } label: {
          MenuChoice(project.name, chosen: project.id == choices.project?.id)
        }
      }
      Divider()
      Button { move(to: nil) } label: {
        MenuChoice("No project", chosen: choices.project == nil)
      }
    } label: {
      WorkChoiceRow("Project", value: choices.project?.name ?? "No project", icon: .hash)
    }
    .workChoiceMenu()
  }

  @ViewBuilder private var computer: some View {
    let computers = context.computers()
    if let chosen = computers.first(where: { $0.gatewayID == gateway }) {
      line
      if computers.count > 1 {
        Menu {
          ForEach(computers) { option in
            ComputerMenuRow(
              title: option.label, symbol: option.kind.symbolName,
              status: ComputerDisplay.nonConnectedStatus(option.status),
              selected: option.gatewayID == gateway
            ) { move(to: option.gatewayID) }
          }
        } label: {
          WorkChoiceRow("Runs on", value: chosen.label, icon: .laptop)
        }
        .workChoiceMenu()
      } else {
        WorkChoiceRow("Runs on", value: chosen.label, icon: .laptop, opens: false)
      }
    }
  }

  @ViewBuilder private func branch(_ choices: WorkStartForm) -> some View {
    switch model.branches {
    case .none: EmptyView()
    case .reading:
      line
      WorkChoiceRow("Starts from", value: "", icon: .branch, opens: false)
    case .failed:
      line
      Button { Task { await model.readBranches() } } label: {
        WorkChoiceRow("Starts from", value: "Try again", icon: .branch, opens: false)
      }
      .buttonStyle(.nessaPress)
    case .ready:
      line
      if let branches = choices.branches {
        BranchChoiceMenu(branches: branches, base: choices.base) {
          model.pick(ownCopyOf: $0)
        } onSearch: {
          sheet = .branches
        }
      }
    }
  }

  /// The first message, large and on top: it is what the sheet is about.
  private func message(_ choices: WorkStartForm) -> some View {
    let store = model.store
    let mentions = choices.project != nil && (place.work.files != nil || place.work.github != nil)
    return VStack(spacing: NessaSpacing.xs) {
      ConnectionStatusBanner(store: store)
      MessageComposer(
        draft: $composer.text, reply: $composer.reply, attachments: $composer.attachments,
        recipient: choices.agent?.displayName ?? "Nessa", dictation: dictation,
        sending: store.busy, connected: store.connected, attachmentPolicy: store.attachmentPolicy,
        submissionAllowed: store.canCreateChat && model.settled,
        placeholder: "What should be done?",
        autoFocus: writesAtOnce, endsEditingOnSend: true, layout: .box, readyToSend: $ready,
        onMention: mentions ? { sheet = .mention } : nil, onSend: start)
    }
  }

  private func takeUpDraft() {
    if let draft {
      if composer.text.isEmpty { composer.text = draft }
    } else {
      composer.live(on: model.store.drafts, as: draftName)
      takeBackReturned()
    }
  }

  /// A first message whose chat couldn't be made comes back to be sent again, with the computer
  /// and the project it was meant for.
  private func takeBackReturned() {
    guard composer.text.isEmpty, composer.attachments.isEmpty else { return }
    let outgoing = context.outgoing
    let computers = [gateway] + context.computers().map(\.gatewayID).filter { $0 != gateway }
    /// The computer it was meant for, while its project is there and nothing else is written for it.
    func owner(of key: OutgoingMessagesViewModel.ReturnedKey) -> GatewayID? {
      computers.first { id in
        guard let there = id == context.gateway ? context : context.on(id),
          there.entry == key.entry
        else { return false }
        return (key.channel.isEmpty
          || there.store.channels.contains { $0.channelId == key.channel })
          && there.store.drafts.draft(DraftShelf.newChat(in: key.channel)) == DraftShelf.Draft()
      }
    }
    let here = OutgoingMessagesViewModel.ReturnedKey(
      entry: place.entry, channel: model.choices.project?.id ?? "")
    guard let key = outgoing.returnedKey(for: here, among: { owner(of: $0) != nil }),
      let computer = owner(of: key)
    else { return }
    if computer != gateway { move(to: computer) }
    move(to: model.store.channels.first { $0.channelId == key.channel })
    guard composer.text.isEmpty, composer.attachments.isEmpty,
      let first = outgoing.takeReturned(channel: key.channel, entry: key.entry)
    else { return }
    composer.text = first.text
    composer.attachments = first.attachments
  }

  private var draftName: String { DraftShelf.newChat(in: model.choices.project?.id ?? "") }

  private func move(to project: NessaChannel?) {
    carryDraft { model.move(to: project) }
  }

  private func move(to gateway: GatewayID) {
    guard let next = context.on(gateway) else { return }
    carryDraft {
      self.gateway = gateway
      model.move(to: next.store, starting: next.work.starting)
    }
  }

  /// What is typed goes along to the new choice, and isn't left behind as a second draft.
  private func carryDraft(_ move: () -> Void) {
    let (shelf, name) = (model.store.drafts, draftName)
    move()
    guard draft == nil, model.store.drafts !== shelf || draftName != name else { return }
    let typed = !composer.text.isEmpty || !composer.attachments.isEmpty
    composer.live(on: model.store.drafts, as: draftName)
    if typed { shelf.remove(name) }
  }

  /// The message moves to the new chat, which opens at once and shows whether it got through.
  private func start() {
    let first = HomeFirstMessage(text: composer.text, attachments: composer.attachments)
    let (place, project) = (place, model.choices.project)
    let id = context.outgoing.start(
      first, as: model.take(), entry: place.entry, store: model.store)
    composer.text = ""
    composer.attachments = []
    NessaKeyboard.dismiss()
    onStarted(GatewayItemID(gateway: place.gateway, raw: id), project)
  }
}
