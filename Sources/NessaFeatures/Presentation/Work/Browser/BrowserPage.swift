import NessaDesignSystem
import SwiftUI

/// Pages open and visited on the computer, and a field that finds one or goes anywhere.
struct BrowserPage: View {
  let context: ProjectPageContext
  @State private var pages: Loaded<[BrowserPageEntry]> = .loading
  @State private var attempt = 0
  @State private var typed = ""
  @FocusState private var typing: Bool

  var body: some View {
    LoadedView(state: pages, retry: { attempt += 1 }) { all in
      let found = BrowserPages(all, matching: typed)
      if all.isEmpty {
        WorkNotice("No pages yet")
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            group("Open", found.open, timed: false)
            ForEach(found.visits) { visits in
              group(Self.name(of: visits.day), visits.pages, timed: true)
            }
          }
          .padding(.horizontal, NessaSpacing.xs)
        }
        .messagesScrollEdges()
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await read() }
      }
    }
    .messagesBar(edge: .bottom) { field }
    .toolbar {
      if context.active {
        ToolbarItem(placement: .primaryAction) {
          Button {
            typing = true
          } label: {
            NessaIcon(.plus)
          }
          .accessibilityLabel("New page")
        }
      }
    }
    .task(
      id: Reading(
        active: context.active, connected: context.place.store.connected, attempt: attempt)
    ) {
      if context.active { await read() }
    }
  }

  private struct Reading: Equatable {
    let active, connected: Bool
    let attempt: Int
  }

  private var field: some View {
    HStack(spacing: NessaSpacing.xs) {
      NessaIcon(.search, size: WorkStyle.rowIcon).foregroundStyle(WorkStyle.quietInk)
      TextField("Search or enter an address", text: $typed)
        .focused($typing)
        .font(MessagesStyle.body)
        .browserAddressInput()
        .onSubmit(go)
      if !typed.isEmpty {
        Button {
          typed = ""
        } label: {
          NessaIcon(.close, size: WorkStyle.rowIcon).foregroundStyle(WorkStyle.quietInk)
            .frame(width: MessagesStyle.controlHeight, height: MessagesStyle.controlHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.nessaPress)
        .accessibilityLabel("Clear")
        .padding(.trailing, -NessaSpacing.sm)
      }
    }
    .padding(.horizontal, NessaSpacing.md)
    .frame(minHeight: BrowserStyle.barHeight)
    .messagesComposerSurface()
    .padding(.horizontal, MessagesStyle.horizontal)
    .padding(.bottom, MessagesStyle.bottomInset)
    .messagesBarGround()
  }

  @ViewBuilder private func group(_ name: String, _ items: [BrowserPageEntry], timed: Bool)
    -> some View
  {
    if !items.isEmpty {
      WorkGroupTitle(name)
      ForEach(items) { item in
        let place = ProjectPlace.page(project: context.project.channelId, address: item.address)
        Button {
          context.place.open(place)
        } label: {
          WorkRow(
            item.title.isEmpty ? BrowserAddress.short(item.address) : item.title,
            detail: BrowserAddress.short(item.address),
            trailing: timed ? Self.time(item.visitedAtMs) : nil,
            chosen: context.place.shown == place
          ) {
            SiteMarkView(
              title: item.title, address: item.address, gateway: context.place.gateway,
              project: context.project.channelId,
              browser: context.place.work.browser)
          }
        }
        .buttonStyle(.nessaPress)
      }
    }
  }

  private static func time(_ milliseconds: Double) -> String {
    Date(timeIntervalSince1970: milliseconds / 1000).formatted(date: .omitted, time: .shortened)
  }
  private static func name(of day: BrowserPages.Day) -> String {
    switch day {
    case .today: "Today"
    case .yesterday: "Yesterday"
    case .earlier(let date): date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
  }

  private func go() {
    guard let url = BrowserAddress.url(for: typed) else { return }
    typed = ""
    typing = false
    context.place.open(
      .page(project: context.project.channelId, address: url.absoluteString))
  }

  private func read() async {
    do {
      guard let port = context.place.work.browser else { throw WorkRefusal.notOffered }
      let project = context.project.channelId
      pages = .ready(
        BrowserPageEntry.joined(
          try await port.pages(of: project), context.place.store.visitedPages(in: project)))
    } catch {
      if !Task.isCancelled, pages.value == nil { pages = .failed(WorkCopy.reason(error)) }
    }
  }
}

/// A site's own icon, or its letter on its color until there is one.
struct SiteMarkView: View {
  let title: String
  let address: String
  let gateway: GatewayID
  let project: String
  let browser: (any BrowserGateway)?
  @State private var icon: SiteIcon?

  var body: some View {
    WorkMark(fill: fill) {
      if let icon {
        icon.image.resizable().scaledToFit()
          .scaleEffect(icon.fills ? 1 : BrowserStyle.markShare)
      } else {
        Text(mark.letter).font(BrowserStyle.markLetter).foregroundStyle(BrowserStyle.markInk)
      }
    }
    .task(id: address) {
      icon = await SiteIcons.shared.icon(
        for: address, gateway: gateway, project: project, browser: browser)
    }
  }

  private var mark: SiteMark {
    SiteMark(title: title, address: address, colors: BrowserStyle.marks.count)
  }
  private var fill: Color {
    if icon != nil { return BrowserStyle.iconGround }
    return mark.color.map { BrowserStyle.marks[$0] } ?? BrowserStyle.localMark
  }
}

extension View {
  /// A field an address or a search is typed into: no corrections, and Return goes there.
  func browserAddressInput() -> some View {
    autocorrectionDisabled()
      .submitLabel(.go)
      #if os(iOS)
        .textInputAutocapitalization(.never)
        .keyboardType(.webSearch)
      #endif
  }
}
