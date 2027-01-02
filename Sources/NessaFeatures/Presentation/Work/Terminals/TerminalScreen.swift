import NessaDesignSystem
import SwiftUI

/// One terminal: its live output, and a message box that types into it.
struct TerminalScreen: View {
  let context: WorkContext
  @State private var model: TerminalModel
  @State private var fit: TerminalFit?
  @State private var attempt = 0
  @State private var renaming = false
  @State private var name = ""
  @State private var closing = false
  @Environment(\.nessaScreenPlacement) private var column
  @Environment(\.scenePhase) private var scenePhase

  init(context: WorkContext, id: String) {
    self.context = context
    _model = State(
      initialValue: TerminalModel(
        id: id, port: context.work.terminals, commands: .of(context.gateway)))
  }

  var body: some View {
    WorkScreen(title: model.info?.title ?? "Terminal", detail: machine, actions: actions) {
      ZStack {
        TerminalOutput(model: model, onFit: resize, onOpen: open)
        switch model.phase {
        case .shown: EmptyView()
        case .opening:
          ProgressView().tint(WorkStyle.quietInk).nessaEntrance(delay: NessaMotion.slow)
        case .failed(let reason): WorkNotice(reason, action: ("Try again", { attempt += 1 }))
        }
      }
    } foot: {
      if model.takesInput {
        TerminalComposer(
          model: model, dictation: context.makeDictation(), connected: context.store.connected)
      }
    }
    .task(id: Showing(live: live, attempt: attempt, sized: fit != nil)) {
      guard live, let fit else { return }
      await model.follow(fit: fit)
    }
    .task(id: live) { if live { await model.watch() } }
    // Its box is gone or can't be typed in, and would leave the keyboard up without it.
    .onChange(of: model.takesInput && context.store.connected) { _, takes in
      if !takes { NessaKeyboard.dismiss() }
    }
    .onChange(of: model.gone) { _, gone in if gone { context.close() } }
    .alert("Rename terminal", isPresented: $renaming) {
      TextField("Name", text: $name)
      Button("Cancel", role: .cancel) {}
      Button("Rename") { model.rename(to: name) }
    }
    .confirmationDialog(
      "Closing it stops what is running in it.", isPresented: $closing, titleVisibility: .visible
    ) {
      Button("Close terminal", role: .destructive) { close() }
    }
  }

  private var machine: String? { model.info.flatMap { $0.runsOn ?? context.computerName } }

  private struct Showing: Equatable {
    let live: Bool
    let attempt: Int
    let sized: Bool
  }
  /// A phone put away lets go of the terminal and comes back to it whole.
  private var live: Bool { context.store.connected && scenePhase != .background }

  private var actions: [NessaAction] {
    let copy = NessaAction("Copy output", icon: .copy) { NessaPasteboard.copy(model.text) }
    let rename = NessaAction("Rename", icon: .compose, enabled: model.info != nil) {
      NessaKeyboard.dismiss()
      name = model.info?.title ?? ""
      renaming = true
    }
    let end = NessaAction("Close terminal", icon: .close) {
      NessaKeyboard.dismiss()
      if model.ended { close() } else { closing = true }
    }
    // Beside its list there is room for copying on its own.
    guard column == .detail else {
      return [NessaAction("More", icon: .more, menu: [copy, rename, end])]
    }
    return [copy, NessaAction("More", icon: .more, menu: [rename, end])]
  }

  private func resize(to next: TerminalFit) {
    let first = fit == nil
    fit = next
    if !first { Task { await model.resize(to: next) } }
  }

  private func open(_ url: URL) {
    let project =
      model.info?.project ?? model.info?.chat.map { context.store.projectID(of: $0) } ?? ""
    context.open(.page(project: project, address: url.absoluteString))
  }

  private func close() {
    Task { if await model.close() { context.close() } }
  }
}
