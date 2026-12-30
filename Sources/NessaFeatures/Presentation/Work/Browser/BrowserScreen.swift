import NessaDesignSystem
import SwiftUI

/// One page, loaded from the web or from a server on the computer. With the whole width of an
/// opened Duo it is a browser: tabs, the address under them, and the page edge to edge.
struct BrowserScreen: View {
  let context: WorkContext
  let project: String
  let address: String
  @State private var model: PageModel
  private let tabs: PageTabs
  @State private var editing = false
  @State private var typed = ""
  @FocusState private var typing: Bool
  @Environment(\.openURL) private var openURL
  @Environment(\.nessaScreenPlacement) private var placement
  @Environment(\.nessaColumnChrome) private var chrome
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(context: WorkContext, project: String, address: String) {
    self.context = context
    self.project = project
    self.address = address
    let tabs = PageTabs.of(project, on: context.gateway)
    self.tabs = tabs
    _model = State(
      initialValue: tabs.page(at: address)
        ?? PageModel(project: project, browser: context.work.browser))
  }

  var body: some View {
    Group {
      if placement == .detail { inColumn } else { alone }
    }
    .onAppear {
      tabs.show(model, at: address)
      model.browser = context.work.browser
      model.leave = { openURL($0) }
      if model.address == nil, let url = URL(string: address) { model.open(url) }
      if address.isEmpty { editing = true }
    }
    .onDisappear { model.answer(false) }
    .onChange(of: model.loading) { _, loading in
      if !loading, model.shown, model.problem == nil, let address = model.address?.absoluteString {
        context.store.visited(address, title: model.title, in: project)
      }
    }
    .alert(
      model.question?.text ?? "",
      isPresented: Binding(get: { model.question != nil }, set: { if !$0 { model.answer(false) } })
    ) {
      if model.question?.choice == true { Button("Cancel", role: .cancel) { model.answer(false) } }
      Button("OK") { model.answer(true) }
    }
  }

  private var title: String { Self.name(of: model, at: address) }
  private static func name(of page: PageModel?, at address: String) -> String {
    if let title = page?.title, !title.isEmpty { return title }
    let short = BrowserAddress.short(page?.address?.absoluteString ?? address)
    return short.isEmpty ? "New page" : short
  }
  private var source: String? {
    model.local ? "from \(context.computerName ?? "your computer")" : nil
  }

  private var alone: some View {
    WorkScreen(title: title, detail: source, actions: [more]) {
      card
    } foot: {
      foot
    }
  }

  /// One tree for both widths, so the page goes on running while the column grows.
  private var inColumn: some View {
    NessaDetailColumn(actions: [more]) {
      if chrome.wide { strip } else { NessaScreenTitle(title, detail: source) }
    } content: {
      VStack(spacing: 0) {
        if chrome.wide { addressRow }
        card
        if !chrome.wide { foot }
      }
    }
  }

  private var card: some View {
    page
      .clipShape(
        RoundedRectangle(
          cornerRadius: chrome.wide ? 0 : BrowserStyle.pageRadius, style: .continuous))
      .padding(.horizontal, chrome.wide ? 0 : WorkStyle.horizontal)
      .padding(.vertical, chrome.wide ? 0 : NessaSpacing.xs)
      .ignoresSafeArea(.container, edges: chrome.wide ? .bottom : [])
  }

  // MARK: Tabs

  private var strip: some View {
    NessaTabStrip(
      tabs.list.addresses.map { .init(id: $0, title: Self.name(of: tabs.page(at: $0), at: $0)) },
      selection: address,
      onSelect: { if $0 != address { show($0) } },
      onClose: close,
      onNew: { if !address.isEmpty { show("") } })
  }

  private func show(_ next: String) { context.replace(.page(project: project, address: next)) }

  private func close(_ tab: String) {
    let next = tabs.close(tab)
    guard tab == address else { return }
    if let next { show(next) } else { context.close() }
  }

  private var addressRow: some View {
    HStack(spacing: NessaSpacing.xxs) {
      NessaIconButton(.chevronLeft, accessibilityLabel: "Previous page", action: model.goBack)
        .disabled(!model.canGoBack)
      NessaIconButton(.chevronRight, accessibilityLabel: "Next page", action: model.goForward)
        .disabled(!model.canGoForward)
      addressField(alignment: .leading)
        .background(
          NessaColor.surface,
          in: RoundedRectangle(cornerRadius: NessaRadius.control, style: .continuous))
      if editing {
        NessaIconButton(.close, accessibilityLabel: "Cancel") { typing = false }
      } else {
        NessaIconButton(
          model.loading ? .stop : .reload,
          accessibilityLabel: model.loading ? "Stop loading" : "Reload",
          action: model.loading ? model.stop : model.reload)
      }
    }
    .padding(.horizontal, NessaSpacing.xs)
    .padding(.bottom, NessaSpacing.xs)
    .onChange(of: typing) { _, typing in if !typing { editing = false } }
  }

  private var page: some View {
    ZStack(alignment: .top) {
      PageWebView(view: model.view)
        .opacity(model.shown && model.problem == nil ? 1 : 0)
      if let problem = model.problem {
        WorkNotice(problem.title, detail: problem.detail, action: ("Try again", model.reload))
      } else if !model.shown, model.address == nil, address.isEmpty {
        NessaEmptyPlace(icon: .site, title: "Search or enter an address")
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
  }

  // MARK: The foot

  private var foot: some View {
    HStack(spacing: NessaSpacing.sm) {
      if !editing {
        button("Previous page", .chevronLeft, enabled: model.canGoBack, run: model.goBack)
          .transition(.opacity)
      }
      addressField(alignment: .center)
        .font(MessagesStyle.body)
        .messagesComposerSurface()
      if editing {
        button("Cancel", .close) { typing = false }.transition(.opacity)
      } else {
        button("Start a chat about this page", .chat, enabled: model.address != nil) {
          startChat()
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

  private func startChat() { context.open(.newChat(project: project, draft: current + "\n")) }

  private func addressField(alignment: Alignment) -> some View {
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
            .frame(maxWidth: .infinity, minHeight: BrowserStyle.barHeight, alignment: alignment)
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
  }

  private func go() {
    let url = BrowserAddress.url(for: typed)
    typing = false
    guard let url else { return }
    let next = url.absoluteString
    if next != address, tabs.page(at: next) != nil {
      if address.isEmpty { _ = tabs.close(address) }
    } else {
      model.open(url)
      tabs.move(address, to: next)
    }
    if next != address { show(next) }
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
        NessaAction(
          "Start a chat about this page", icon: .chat, enabled: model.address != nil,
          run: startChat),
        NessaAction("Copy address", icon: .copy) { NessaPasteboard.copy(current) },
        NessaAction("Open in browser", icon: .site, enabled: !model.local && model.address != nil) {
          if let address = model.address { openURL(address) }
        },
      ])
  }
}
