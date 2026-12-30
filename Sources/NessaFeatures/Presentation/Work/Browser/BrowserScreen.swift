import NessaDesignSystem
import SwiftUI

/// One page, loaded from the web or from a server on the computer.
struct BrowserScreen: View {
  let context: WorkContext
  let project: String
  let address: String
  @State private var model: PageModel
  @State private var editing = false
  @State private var typed = ""
  @FocusState private var typing: Bool
  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(context: WorkContext, project: String, address: String) {
    self.context = context
    self.project = project
    self.address = address
    _model = State(initialValue: PageModel(project: project, browser: context.work.browser))
  }

  var body: some View {
    WorkScreen(
      title: title, detail: model.local ? "from \(context.computerName ?? "your computer")" : nil,
      actions: [more]
    ) {
      page
        .padding(.horizontal, WorkStyle.horizontal)
        .padding(.vertical, NessaSpacing.xs)
    } foot: {
      foot
    }
    .onAppear {
      model.leave = { openURL($0) }
      if model.address == nil, let url = URL(string: address) { model.open(url) }
    }
    .onDisappear { model.answer(false) }
    .onChange(of: model.loading) { _, loading in
      if !loading, model.shown, model.problem == nil, let address = model.address?.absoluteString {
        context.store.visited(address, title: model.title, in: project)
      }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase != .inactive { Task { await model.moved(toBackground: phase == .background) } }
    }
    .alert(
      model.question?.text ?? "",
      isPresented: Binding(get: { model.question != nil }, set: { if !$0 { model.answer(false) } })
    ) {
      if model.question?.choice == true { Button("Cancel", role: .cancel) { model.answer(false) } }
      Button("OK") { model.answer(true) }
    }
  }

  private var title: String {
    if !model.title.isEmpty { return model.title }
    return BrowserAddress.short(model.address?.absoluteString ?? address)
  }

  private var page: some View {
    ZStack(alignment: .top) {
      PageWebView(view: model.view)
        .opacity(model.shown && model.problem == nil ? 1 : 0)
      if let problem = model.problem {
        WorkNotice(problem.title, detail: problem.detail, action: ("Try again", model.reload))
      } else if !model.shown {
        ProgressView().tint(WorkStyle.quietInk)
          .nessaEntrance(delay: NessaMotion.slow)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      if model.shown, model.loading {
        GeometryReader { room in
          BrowserStyle.progressInk.frame(width: room.size.width * model.progress)
        }
        .frame(height: BrowserStyle.progressHeight)
        .accessibilityHidden(true)
        .transition(.opacity)
      }
    }
    .animation(reduceMotion ? nil : NessaMotion.standard(), value: model.progress)
    .animation(reduceMotion ? nil : NessaMotion.standard(), value: model.loading)
    .background(BrowserStyle.pageGround)
    .clipShape(RoundedRectangle(cornerRadius: BrowserStyle.pageRadius, style: .continuous))
  }

  // MARK: The foot

  private var foot: some View {
    HStack(spacing: NessaSpacing.sm) {
      if !editing {
        button("Previous page", .chevronLeft, enabled: model.canGoBack, run: model.goBack)
          .transition(.opacity)
      }
      addressField
      if editing {
        button("Cancel", .close) { typing = false }.transition(.opacity)
      } else {
        button("Start a chat about this page", .chat, enabled: model.address != nil) {
          context.open(.newChat(project: project, draft: current + "\n"))
        }
        .transition(.opacity)
      }
    }
    .foregroundStyle(WorkStyle.ink)
    .padding(.horizontal, MessagesStyle.horizontal)
    .padding(.bottom, MessagesStyle.bottomInset)
    .animation(reduceMotion ? nil : NessaMotion.morph, value: editing)
    .onChange(of: typing) { _, typing in if !typing { editing = false } }
  }

  private var current: String { model.address?.absoluteString ?? address }

  private var addressField: some View {
    Group {
      if editing {
        TextField("Search or enter an address", text: $typed)
          .focused($typing)
          .browserAddressInput()
          .onSubmit(go)
          .onAppear { typing = true }
      } else {
        Button {
          typed = current
          editing = true
        } label: {
          Text(BrowserAddress.short(current))
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: BrowserStyle.barHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.nessaPress)
        .accessibilityLabel("Address, \(BrowserAddress.short(current))")
        .accessibilityHint("Opens another page")
      }
    }
    .font(MessagesStyle.body)
    .padding(.horizontal, NessaSpacing.md)
    .frame(minHeight: BrowserStyle.barHeight)
    .messagesComposerSurface()
  }

  private func go() {
    let url = BrowserAddress.url(for: typed)
    typing = false
    if let url { model.open(url) }
  }

  private func button(
    _ name: String, _ icon: NessaIconName, enabled: Bool = true, run: @escaping () -> Void
  ) -> some View {
    Button(action: run) {
      NessaIcon(icon)
        .frame(width: BrowserStyle.barHeight, height: BrowserStyle.barHeight)
        .contentShape(Circle())
        .messagesGlass()
    }
    .buttonStyle(.nessaPress)
    .disabled(!enabled)
    .accessibilityLabel(name)
  }

  private var more: NessaAction {
    NessaAction(
      "More", icon: .more,
      menu: [
        model.loading
          ? NessaAction("Stop loading", icon: .stop, run: model.stop)
          : NessaAction("Reload", icon: .reload, run: model.reload),
        NessaAction(
          "Next page", icon: .chevronRight, enabled: model.canGoForward, run: model.goForward),
        NessaAction("Copy address", icon: .copy) { NessaPasteboard.copy(current) },
        NessaAction("Open in browser", icon: .site, enabled: !model.local && model.address != nil) {
          if let address = model.address { openURL(address) }
        },
      ])
  }
}
