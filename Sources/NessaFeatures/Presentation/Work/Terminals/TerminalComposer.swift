import NessaDesignSystem
import SwiftUI

/// The message box as a terminal's keyboard: a line is written and corrected on the phone, then
/// sent whole. The keys a phone lacks stand above it.
struct TerminalComposer: View {
  let model: TerminalModel
  let connected: Bool
  @State private var dictation: DictationViewModel
  @State private var draft = ""
  @State private var control = false
  @State private var pressed = 0
  @FocusState private var focused: Bool
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(model: TerminalModel, dictation: DictationViewModel, connected: Bool) {
    self.model = model
    self.connected = connected
    _dictation = State(initialValue: dictation)
  }

  var body: some View {
    VStack(spacing: 0) {
      if let failure = model.failure {
        Text(failure)
          .font(WorkStyle.rowDetail).foregroundStyle(WorkStyle.quietInk)
          .padding(.vertical, NessaSpacing.xxs)
      }
      if focused { past }
      keys
      HStack(alignment: .bottom, spacing: NessaSpacing.sm) {
        add
        field
      }
      .padding(.horizontal, MessagesStyle.horizontal)
      .padding(.bottom, MessagesStyle.bottomInset)
    }
    .foregroundStyle(WorkStyle.ink)
    .disabled(!connected)
    .opacity(connected ? 1 : NessaMotion.disabledOpacity)
    .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: pressed)
    .onChange(of: draft) { before, after in
      typed(after, over: before)
      takeBack()
    }
    .onChange(of: model.returned) { _, _ in takeBack() }
    .onChange(of: dictation.transcriptRevision) { _, _ in
      if !dictation.transcript.isEmpty { draft = dictation.transcript }
    }
    .onChange(of: scenePhase) { _, phase in if phase == .background { dictation.cancel() } }
    .onDisappear {
      dictation.cancel()
      if focused { NessaKeyboard.dismiss() }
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

  // MARK: Commands run before

  @ViewBuilder private var past: some View {
    ForEach(model.commands.history.starting(with: draft), id: \.self) { command in
      Button {
        draft = command
        pressed += 1
      } label: {
        HStack(spacing: NessaSpacing.sm) {
          Image(systemName: "clock").font(TerminalStyle.pastIcon).foregroundStyle(
            WorkStyle.faintInk)
          Text(
            "\(draft)\(Text(command.dropFirst(draft.count)).foregroundStyle(WorkStyle.faintInk))"
          )
          .font(TerminalStyle.commandFont)
          .lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, TerminalStyle.horizontal + NessaSpacing.xs)
        .frame(minHeight: TerminalStyle.keyHeight)
        .contentShape(Rectangle())
      }
      .buttonStyle(.nessaPress)
      .accessibilityLabel(command)
    }
  }

  // MARK: Keys

  private var keys: some View {
    HStack(spacing: 0) {
      key("Escape", "escape") { model.press(.escape) }
      key("Tab", "arrow.right.to.line") {
        model.press(.tab, after: draft)
        draft = ""
      }
      key("Control", "control", chosen: control) { control.toggle() }
      key("Up", "arrow.up") { model.press(.up) }.buttonRepeatBehavior(.enabled)
      key("Down", "arrow.down") { model.press(.down) }.buttonRepeatBehavior(.enabled)
      key("Stop", "square.fill") { model.press(.interrupt) }
      if focused {
        key("Hide keyboard", "keyboard.chevron.compact.down") { NessaKeyboard.dismiss() }
      }
    }
    .padding(.horizontal, MessagesStyle.horizontal)
  }

  private func key(
    _ name: String, _ symbol: String, chosen: Bool = false, run: @escaping () -> Void
  ) -> some View {
    Button {
      if name != "Control" { control = false }
      pressed += 1
      run()
    } label: {
      Image(systemName: symbol)
        .font(TerminalStyle.keyIcon)
        .imageScale(symbol == "square.fill" ? .small : .medium)
        .foregroundStyle(chosen ? TerminalStyle.chosenKeyInk : TerminalStyle.keyInk)
        .frame(maxWidth: .infinity, minHeight: TerminalStyle.keyHeight)
        .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel(name)
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }

  // MARK: The box

  private var add: some View {
    Menu {
      Button("Paste", systemImage: "doc.on.clipboard") {
        if let text = NessaPasteboard.text { draft += text }
      }
      let commands = model.commands.history.commands.prefix(5)
      if !commands.isEmpty {
        Section("Run before") {
          ForEach(commands, id: \.self) { command in
            Button(command) { draft = command }
          }
        }
      }
    } label: {
      NessaIcon(.plus)
        .frame(width: MessagesStyle.composerHeight, height: MessagesStyle.composerHeight)
        .contentShape(Circle())
        .messagesGlass()
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel("Add")
  }

  private var field: some View {
    HStack(alignment: .bottom, spacing: NessaSpacing.xs) {
      TextField(
        "Command", text: $draft, prompt: Text("Type a command").font(MessagesStyle.body),
        axis: .vertical
      )
      .focused($focused)
      .disabled(dictation.active)
      .font(TerminalStyle.commandFont)
      .lineLimit(1...6)
      .commandInput()
      .submitLabel(.send)
      .padding(.vertical, NessaSpacing.sm)
      trailing
        .frame(height: MessagesStyle.composerHeight)
        .animation(reduceMotion ? nil : NessaMotion.morph, value: draft.isEmpty)
    }
    .padding(.horizontal, NessaSpacing.md)
    .frame(minHeight: MessagesStyle.composerHeight)
    .messagesComposerSurface()
  }

  @ViewBuilder private var trailing: some View {
    if dictation.state == .finishing {
      ProgressView().accessibilityLabel("Finishing dictation")
    } else if draft.isEmpty || dictation.active {
      Button {
        dictation.toggle()
      } label: {
        Group {
          if dictation.active {
            Image(systemName: "stop.circle.fill").font(MessagesStyle.icon)
          } else {
            NessaIcon(.wave)
          }
        }
        .foregroundStyle(dictation.active ? MessagesStyle.danger : MessagesStyle.secondary)
        .frame(width: MessagesStyle.controlHeight, height: MessagesStyle.controlHeight)
        .contentShape(Rectangle())
      }
      .buttonStyle(.nessaPress)
      .accessibilityLabel(dictation.active ? "Stop dictation" : "Dictate command")
      .transition(.scale(scale: MessagesStyle.swapScale).combined(with: .opacity))
    } else {
      Button(action: send) {
        Image(systemName: "arrow.up").font(MessagesStyle.title)
          // Its circle keeps one size.
          .dynamicTypeSize(.large)
          .foregroundStyle(MessagesStyle.outgoingInk)
          .frame(width: MessagesStyle.sendButton, height: MessagesStyle.sendButton)
          .background(MessagesStyle.outgoingFill, in: Circle())
      }
      .buttonStyle(NessaPressStyle(scale: MessagesStyle.sendPressScale))
      .accessibilityLabel("Run command")
      .transition(.scale(scale: MessagesStyle.swapScale).combined(with: .opacity))
    }
  }

  private func send() {
    pressed += 1
    control = false
    model.run(draft)
    draft = ""
  }

  /// Return runs the line, also an empty one, and a letter after Control goes on its own.
  private func takeBack() {
    if let text = model.takeReturned(over: draft) { draft = text }
  }

  private func typed(_ after: String, over before: String) {
    guard focused, let letter = TerminalInput.typed(after, since: before) else { return }
    if letter == "\n" {
      draft = before
      send()
    } else if control {
      control = false
      draft = before
      model.control(letter)
    }
  }
}
