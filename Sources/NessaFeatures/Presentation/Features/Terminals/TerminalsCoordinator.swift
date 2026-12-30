import NessaDesignSystem
import SwiftUI

/// Coordinator of a project's terminals: follows the computer's list, starts new ones, and
/// opens the chosen one as a place of its own.
struct TerminalsCoordinator: View {
  let context: ProjectPageContext

  @State private var terminals: [NessaTerminal] = []
  @State private var isLoading = true
  @State private var errorMessage: String?
  @State private var attempt = 0

  @State private var showingNewSheet = false
  @State private var newTitleDraft = ""
  @State private var newCommandDraft = ""
  @State private var isCreating = false
  @State private var createError: String?
  @State private var closeFailure: String?

  private struct Following: Hashable {
    let project: String
    let connected: Bool
    let attempt: Int
  }

  var body: some View {
    TimelineView(.everyMinute) { time in
      TerminalsScreen(
        values: values(now: time.date),
        onSelectTerminal: { context.place.open(.terminal($0)) },
        onNewTerminal: {
          createError = nil
          showingNewSheet = true
        },
        onClose: close,
        onRetry: { attempt += 1 }
      )
    }
    .task(
      id: Following(
        project: context.project.channelId, connected: context.place.store.connected,
        attempt: attempt)
    ) {
      await follow()
    }
    .alert(
      closeFailure ?? "",
      isPresented: Binding(get: { closeFailure != nil }, set: { if !$0 { closeFailure = nil } })
    ) {}
    .sheet(isPresented: $showingNewSheet) {
      NewTerminalScreen(
        values: NewTerminalValues(
          workingFolder: context.project.name,
          isCreating: isCreating,
          errorMessage: createError
        ),
        titleDraft: $newTitleDraft,
        initialCommand: $newCommandDraft,
        onCreate: createTerminal,
        onClose: { showingNewSheet = false }
      )
    }
  }

  private func values(now: Date) -> TerminalsScreenValues {
    let store = context.place.store
    let project = context.project.channelId
    var open: String?
    if case .terminal(let id) = context.place.shown { open = id }
    let values = TerminalsScreenValues.build(
      from: terminals,
      projectID: project,
      projectChatIDs: Set(store.conversations(inChannel: project).map(\.id)),
      chatName: { id in store.conversations.first { $0.id == id }.map { _ in store.chatName(id) } },
      selectedTerminalID: open,
      canCreate: context.place.work.terminals != nil && store.connected,
      now: now
    )
    return TerminalsScreenValues(
      running: values.running,
      finished: values.finished,
      selectedTerminalID: values.selectedTerminalID,
      isLoading: isLoading,
      errorMessage: terminals.isEmpty ? errorMessage : nil,
      canCreate: values.canCreate
    )
  }

  /// The computer sends the list again whenever a terminal starts, ends or changes.
  private func follow() async {
    guard let port = context.place.work.terminals else {
      isLoading = false
      errorMessage = WorkCopy.notOffered
      return
    }
    isLoading = terminals.isEmpty
    errorMessage = nil
    do {
      for await all in try await port.terminals() {
        terminals = all
        isLoading = false
      }
    } catch {
      if !Task.isCancelled {
        isLoading = false
        errorMessage = WorkCopy.reason(error)
      }
    }
  }

  /// Stops what still runs in it, too.
  private func close(_ id: String) {
    Task {
      do { try await context.place.work.terminals?.close(id) } catch {
        closeFailure = "Couldn’t close the terminal."
      }
    }
  }

  private func createTerminal() {
    guard let port = context.place.work.terminals, !isCreating else { return }
    isCreating = true
    createError = nil
    let title = newTitleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    let command = newCommandDraft.trimmingCharacters(in: .whitespacesAndNewlines)

    Task {
      defer { isCreating = false }
      do {
        let opened = try await port.open(in: context.project.channelId)
        if !title.isEmpty {
          try? await port.rename(opened.id, to: title)
        }
        if !command.isEmpty {
          TerminalModel(
            id: opened.id, port: port, commands: TerminalCommands.of(context.place.gateway)
          ).run(command)
        }
        showingNewSheet = false
        newTitleDraft = ""
        newCommandDraft = ""
        context.place.open(.terminal(opened.id))
      } catch {
        createError = "Couldn’t open a terminal."
      }
    }
  }
}
