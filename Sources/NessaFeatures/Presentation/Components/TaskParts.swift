import NessaDesignSystem
import SwiftUI

extension NessaTaskStatus {
  var glyph: NessaStatusGlyph.Kind {
    switch self {
    case .backlog: .backlog
    case .todo: .todo
    case .working: .working
    case .review: .review
    case .done: .done
    case .canceled: .canceled
    }
  }
  /// The statuses a menu offers, in board order.
  static let menuOrder: [NessaTaskStatus] = [.backlog, .todo, .working, .review, .done, .canceled]
}

extension NessaTaskPriority {
  var glyph: NessaPriorityGlyph.Kind {
    switch self {
    case .none: .none
    case .urgent: .urgent
    case .high: .high
    case .medium: .medium
    case .low: .low
    }
  }
}

/// What the task screens call projects, conversations and people.
struct TaskNames {
  let project: (String) -> String
  let thread: (String) -> String
  /// The gateway's name for a chat's agent.
  let agent: (String) -> String?

  @MainActor init(store: MessagesViewModel) {
    let channels = store.channels
    project = { id in
      channels.first { $0.channelId == id }?.name
        ?? (id == NessaChannel.defaultID ? NessaChannel.noProject.name : "Project")
    }
    thread = { id in
      // A project's coordinator chat leads under that name; any other thread by its agent.
      channels.contains { $0.coordinatorConversationId == id }
        ? "Coordinator" : store.agentName(for: id)
    }
    agent = { store.knownAgent(for: $0) }
  }

  init(
    project: @escaping (String) -> String, thread: @escaping (String) -> String,
    agent: @escaping (String) -> String? = { _ in nil }
  ) {
    self.project = project
    self.thread = thread
    self.agent = agent
  }

  func actor(_ actor: NessaTaskActor) -> String {
    switch actor.kind {
    case .person: "you"
    case .thread: thread(actor.id)
    case .tracker: actor.id == "github" ? "GitHub" : actor.id
    case .other: "Someone"
    }
  }
}

/// A menu item, checked when it is the current choice.
struct MenuChoice: View {
  let title: String
  let chosen: Bool
  init(_ title: String, chosen: Bool) {
    self.title = title
    self.chosen = chosen
  }
  var body: some View {
    if chosen { Label(title, systemImage: "checkmark") } else { Text(title) }
  }
}
