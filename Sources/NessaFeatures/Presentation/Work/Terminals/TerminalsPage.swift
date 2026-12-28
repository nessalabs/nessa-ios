import NessaDesignSystem
import SwiftUI

/// The project's terminals, running and finished, kept current while the page is shown.
struct TerminalsPage: View {
  let context: ProjectPageContext
  @State private var terminals: Loaded<[NessaTerminal]> = .loading
  @State private var attempt = 0
  @State private var opening = false
  @State private var failure: String?

  var body: some View {
    LoadedView(state: terminals, retry: { attempt += 1 }) { all in
      let groups = TerminalGroups(
        all, of: context.project.channelId,
        chats: Set(store.conversations(inChannel: context.project.channelId).map(\.id)))
      if groups.isEmpty {
        WorkNotice("No terminals open", action: ("Open one", open))
      } else {
        TimelineView(.everyMinute) { time in
          ScrollView {
            LazyVStack(spacing: 0) {
              group("Running", groups.running, now: time.date)
              group("Finished", groups.finished, now: time.date)
            }
            .padding(.horizontal, NessaSpacing.xs)
          }
          .messagesScrollEdges()
        }
      }
    }
    .toolbar {
      if context.active, context.place.work.terminals != nil {
        ToolbarItem(placement: .primaryAction) {
          Button(action: open) { NessaIcon(.plus) }
            .disabled(opening || !store.connected)
            .accessibilityLabel("New terminal")
        }
      }
    }
    .task(id: Following(active: context.active, connected: store.connected, attempt: attempt)) {
      if context.active { await follow() }
    }
    .alert(
      failure ?? "",
      isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
    ) {
      Button("OK") {}
    }
  }

  private struct Following: Equatable {
    let active, connected: Bool
    let attempt: Int
  }
  private var store: MessagesViewModel { context.place.store }

  @ViewBuilder private func group(_ name: String, _ items: [NessaTerminal], now: Date) -> some View
  {
    if !items.isEmpty {
      WorkGroupTitle(name)
      ForEach(items) { item in
        Button {
          context.place.open(.terminal(item.id))
        } label: {
          WorkRow(
            item.title, detail: detail(item),
            trailing: RelativeAge.short(sinceMs: item.changedAtMs, now: now),
            chosen: context.place.shown == .terminal(item.id)
          ) {
            WorkMark { NessaIcon(.terminal, size: WorkStyle.rowIcon) }
          }
        }
        .buttonStyle(.nessaPress)
        .contextMenu {
          Button(item.running ? "Stop and close" : "Close", role: .destructive) { close(item) }
        }
      }
    }
  }

  /// What the program says about itself, else the chat that started it, else where it runs.
  private func detail(_ item: NessaTerminal) -> String {
    if let status = item.status, !status.isEmpty { return status }
    if let status = item.exitStatus, status != 0 { return "Ended with code \(status)" }
    if let chat = item.chat, store.conversations.contains(where: { $0.id == chat }) {
      return store.chatName(chat)
    }
    return item.folder.split(separator: "/").last.map(String.init) ?? item.folder
  }

  private func follow() async {
    do {
      guard let port = context.place.work.terminals else { throw WorkRefusal.notOffered }
      for await all in try await port.terminals() { terminals = .ready(all) }
    } catch {
      if !Task.isCancelled, terminals.value == nil { terminals = .failed(WorkCopy.reason(error)) }
    }
  }

  private func open() {
    guard let port = context.place.work.terminals, !opening else { return }
    opening = true
    Task {
      defer { opening = false }
      do {
        let opened = try await port.open(in: context.project.channelId)
        context.place.open(.terminal(opened.id))
      } catch {
        failure = "Couldn’t open a terminal."
      }
    }
  }

  private func close(_ item: NessaTerminal) {
    Task {
      do { try await context.place.work.terminals?.close(item.id) } catch {
        failure = "Couldn’t close \(item.title)."
      }
    }
  }
}
