import NessaDesignSystem
import SwiftUI

/// Coordinator bridging ``ProjectPageContext``, ``TerminalsGateway``, and ``TerminalModel``
/// to ``TerminalsScreen``, ``TerminalSessionScreen``, and ``NewTerminalScreen``.
///
/// Live command history recording delegates to ``TerminalModel``, which only stores
/// commands that were echoed on screen so passwords are never saved in history.
struct TerminalsCoordinator: View {
  private let context: ProjectPageContext
  private let onBack: (() -> Void)?

  @State private var terminals: [NessaTerminal] = []
  @State private var isLoading = true
  @State private var errorMessage: String?
  @State private var selectedTerminalID: String?
  @State private var activeModel: TerminalModel?
  @State private var commandDraft = ""

  @State private var showingNewSheet = false
  @State private var newTitleDraft = ""
  @State private var newCommandDraft = ""
  @State private var isCreating = false
  @State private var createError: String?

  init(context: ProjectPageContext, onBack: (() -> Void)? = nil) {
    self.context = context
    self.onBack = onBack
  }

  var body: some View {
    Group {
      if let activeModel, let selectedTerminalID {
        TerminalSessionScreen(
          values: sessionValues(for: selectedTerminalID, model: activeModel),
          commandDraft: $commandDraft,
          onBack: {
            self.selectedTerminalID = nil
            self.activeModel = nil
          },
          onRunCommand: {
            let text = commandDraft
            commandDraft = ""
            activeModel.run(text)
          },
          onInterrupt: {
            activeModel.press(.interrupt)
          },
          onCloseTerminal: {
            closeTerminal(id: selectedTerminalID)
          }
        )
        .task(id: selectedTerminalID) {
          await activeModel.follow(fit: TerminalFit(cols: 80, rows: 24))
        }
      } else {
        TerminalsScreen(
          values: listValues,
          onBack: onBack,
          onSelectTerminal: openTerminal,
          onNewTerminal: {
            createError = nil
            showingNewSheet = true
          },
          onRefresh: {
            Task { await watchTerminals() }
          }
        )
      }
    }
    .task(id: context.project.channelId) {
      await watchTerminals()
    }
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

  private var listValues: TerminalsScreenValues {
    let chatIDs = Set(context.place.store.conversations(inChannel: context.project.channelId).map(\.id))
    var values = TerminalsScreenValues.build(
      from: terminals,
      projectID: context.project.channelId,
      projectChatIDs: chatIDs,
      selectedTerminalID: selectedTerminalID,
      canCreate: context.place.work.terminals != nil && context.place.store.connected
    )
    if isLoading || errorMessage != nil {
      values = TerminalsScreenValues(
        running: values.running,
        finished: values.finished,
        selectedTerminalID: values.selectedTerminalID,
        isLoading: isLoading,
        errorMessage: errorMessage,
        canCreate: values.canCreate
      )
    }
    return values
  }

  private func sessionValues(for id: String, model: TerminalModel) -> TerminalSessionValues {
    let info = model.info ?? terminals.first { $0.id == id }
    let title = info?.title ?? "Terminal"
    let statusText: String
    if model.ended {
      if let code = model.exitStatus {
        statusText = code == 0 ? "Ended cleanly" : "Ended with code \(code)"
      } else {
        statusText = "Finished"
      }
    } else if let info {
      statusText = TerminalRowValue.outcome(for: info)
    } else {
      statusText = "Running"
    }

    let renderedLines = model.text.isEmpty ? [] : model.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    return TerminalSessionValues(
      id: id,
      title: title,
      statusText: statusText,
      isRunning: !model.ended,
      exitStatus: model.exitStatus,
      outputLines: renderedLines,
      recentCommands: Array(model.commands.history.commands.prefix(5)),
      isConnected: context.place.store.connected,
      failureMessage: model.failure
    )
  }

  private func watchTerminals() async {
    guard let port = context.place.work.terminals else {
      isLoading = false
      errorMessage = WorkCopy.notOffered
      return
    }
    isLoading = true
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

  private func openTerminal(_ id: String) {
    selectedTerminalID = id
    activeModel = TerminalModel(
      id: id,
      port: context.place.work.terminals,
      commands: TerminalCommands.of(context.place.gateway)
    )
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
        showingNewSheet = false
        newTitleDraft = ""
        newCommandDraft = ""
        openTerminal(opened.id)
        if !command.isEmpty {
          activeModel?.run(command)
        }
      } catch {
        createError = "Couldn't open a terminal."
      }
    }
  }

  private func closeTerminal(id: String) {
    guard let port = context.place.work.terminals else { return }
    Task {
      try? await port.close(id)
      selectedTerminalID = nil
      activeModel = nil
    }
  }
}
