import NessaDesignSystem
import SwiftUI

/// One handoff: whose it is, how it stands, and the answer or the way back.
struct HandoffScreen: View {
  let context: WorkContext
  let id: String
  /// Where it was opened from.
  let project: String?
  @State private var model = HandoffsModel()
  /// The project an accepted chat goes into; `nil` for none.
  @State private var goesInto: String?
  @State private var busy: Doing?
  @State private var answering: Handoff?
  /// Why the last answer changed nothing.
  @State private var said: String?
  @State private var asking = false
  private enum Doing { case accepting, declining, ending }

  init(context: WorkContext, id: String, project: String?) {
    self.context = context
    self.id = id
    self.project = project
    _goesInto = State(initialValue: project)
  }

  private var port: (any HandoffsGateway)? { context.work.handoffs }
  /// While it is being answered it may leave the list, and still stands here.
  private var handoff: Handoff? {
    model.list.value?.items.first { $0.id == id } ?? (busy == nil ? nil : answering)
  }
  private var projects: [NessaChannel] {
    context.store.channels.filter { $0.channelId != NessaChannel.defaultID }
  }

  var body: some View {
    let handoff = handoff
    WorkScreen(title: "Handoff", actions: handoff.map(actions) ?? []) {
      LoadedView(state: model.list, retry: { Task { await model.read(port) } }) { _ in
        if let handoff {
          content(handoff)
        } else {
          WorkNotice(said ?? "This handoff is over")
        }
      }
    } foot: {
      if let handoff { foot(handoff) }
    }
    .task(id: context.store.connectionRevision) { await model.follow(port) }
    .confirmationDialog("Take this chat back?", isPresented: $asking, titleVisibility: .visible) {
      Button("Take Back", role: .destructive) { end() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("What \(handoff?.person ?? "the other person") wrote is left out.")
    }
  }

  private func actions(_ handoff: Handoff) -> [WorkAction] {
    guard let chat = handoff.chat, context.store.conversations.contains(where: { $0.id == chat })
    else { return [] }
    return [WorkAction("Open the chat", icon: .chat) { context.openChat(chat) }]
  }

  // MARK: - Content

  private func content(_ handoff: Handoff) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: HandoffsStyle.gap) {
        HStack(spacing: NessaSpacing.sm) {
          PersonDisc(handoff.person, size: HandoffsStyle.largePerson)
          VStack(alignment: .leading, spacing: 2) {
            Text(context.title(handoff))
              .font(HandoffsStyle.title).foregroundStyle(WorkStyle.ink)
              .fixedSize(horizontal: false, vertical: true)
              .accessibilityAddTraits(.isHeader)
            TimelineView(.everyMinute) { _ in
              Text(HandoffCopy.from(handoff))
                .font(HandoffsStyle.detail).foregroundStyle(WorkStyle.quietInk)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        if let words = said ?? handoff.note {
          Text(HandoffCopy.sentence(words, about: handoff.person))
            .font(WorkStyle.body)
            .foregroundStyle(WorkStyle.quietInk)
            .fixedSize(horizontal: false, vertical: true)
        }
        if handoff.offered {
          VStack(spacing: 0) {
            HandoffFact(icon: .chat, name: "Whole chat") {
              if let size = HandoffCopy.size(handoff) {
                Text(size).foregroundStyle(WorkStyle.quietInk)
              }
            }
            HandoffFact(icon: .folder, name: "Goes into") { destination }
          }
        }
      }
      .padding(.horizontal, WorkStyle.horizontal)
      .padding(.top, NessaSpacing.sm)
      .padding(.bottom, NessaSpacing.xl)
    }
    .scrollBounceBehavior(.basedOnSize)
    .messagesScrollEdges()
  }

  private var destination: some View {
    let name = projects.first { $0.channelId == goesInto }?.name ?? NessaChannel.noProject.name
    return Menu {
      Picker("Goes into", selection: $goesInto) {
        ForEach(projects, id: \.channelId) { Text($0.name).tag(String?.some($0.channelId)) }
        Text(NessaChannel.noProject.name).tag(String?.none)
      }
    } label: {
      HStack(spacing: NessaSpacing.xs) {
        Text(name).lineLimit(1)
        NessaIcon(.chevronDown, size: ArtifactsStyle.choiceMark)
      }
      .foregroundStyle(WorkStyle.quietInk)
      .frame(minHeight: WorkStyle.tabHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .disabled(busy != nil)
    .accessibilityLabel("Goes into")
    .accessibilityValue(name)
  }

  // MARK: - Answering

  @ViewBuilder private func foot(_ handoff: Handoff) -> some View {
    if handoff.offered {
      HStack(spacing: NessaSpacing.xs + 2) {
        Button(busy == .declining ? "Declining…" : "Decline", action: decline)
          .buttonStyle(WorkButtonStyle())
        Button(busy == .accepting ? "Opening…" : "Accept", action: accept)
          .buttonStyle(WorkButtonStyle(primary: true))
      }
      .disabled(busy != nil)
      .workFoot()
    } else if let wish = handoff.wish {
      Button(name(wish)) { if wish == .takeBack { asking = true } else { end() } }
        .buttonStyle(WorkButtonStyle())
        .disabled(busy != nil)
        .workFoot()
    }
  }
  private func name(_ wish: HandoffWish) -> String {
    switch wish {
    case .cancel: "Cancel Handoff"
    case .takeBack: busy == .ending ? "Taking back…" : "Take Back"
    case .handBack: busy == .ending ? "Handing back…" : "Hand Back"
    }
  }

  private func accept() {
    let project = projects.contains { $0.channelId == goesInto } ? goesInto : nil
    act(.accepting) { try await $0.accept(id, into: project) } then: { outcome in
      guard let chat = outcome.chat else { return context.close() }
      // The list has to know the chat before it can open.
      try? await context.store.refreshList()
      context.close()
      context.openChat(chat)
    }
  }
  private func decline() {
    act(.declining) { try await $0.decline(id) } then: { _ in context.close() }
  }
  private func end() {
    guard let handoff, let chat = handoff.chat, let wish = handoff.wish else { return }
    act(.ending) { try await $0.end(chat: chat, by: wish) } then: { _ in
      if wish == .cancel { context.close() } else { await model.read(port) }
    }
  }

  /// Does one thing at a time; what it says stays on the screen, where it was asked.
  private func act(
    _ doing: Doing, _ ask: @escaping @MainActor (any HandoffsGateway) async throws -> HandoffOutcome,
    then: @escaping @MainActor (HandoffOutcome) async -> Void
  ) {
    guard busy == nil, let port else { return }
    answering = handoff
    busy = doing
    said = nil
    Task {
      defer { busy = nil }
      do {
        let outcome = try await ask(port)
        if let stays = outcome.stays {
          said = stays
          await model.read(port)
        } else {
          await then(outcome)
        }
      } catch {
        said = HandoffCopy.failure(error)
        await model.read(port)
      }
    }
  }
}

/// One line about what is handed over.
private struct HandoffFact<Value: View>: View {
  let icon: NessaIconName
  let name: String
  @ViewBuilder let value: Value

  var body: some View {
    HStack(spacing: NessaSpacing.sm) {
      NessaIcon(icon, size: HandoffsStyle.factIcon).foregroundStyle(WorkStyle.quietInk)
      Text(name).foregroundStyle(WorkStyle.ink)
      Spacer(minLength: NessaSpacing.xs)
      value
    }
    .font(WorkStyle.body)
    .frame(minHeight: HandoffsStyle.factHeight)
  }
}
