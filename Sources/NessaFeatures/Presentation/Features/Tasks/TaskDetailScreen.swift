import NessaDesignSystem
import SwiftUI

/// Actions emitted by ``TaskDetailScreen`` to its coordinator.
struct TaskDetailActions {
  let back: (() -> Void)?
  let changeStatus: (NessaTaskStatus) -> Void
  let changePriority: (NessaTaskPriority) -> Void
  let openChat: (String) -> Void
  /// False when the comment wasn’t taken.
  let postComment: (String) async -> Bool
}

/// Pure drawing screen for a single task: title, properties in `NessaPropertyList`,
/// description, and activity timeline.
struct TaskDetailScreen: View {
  @Environment(\.nessaMetrics) private var metrics

  let detail: TaskDetailValue?
  let errorMessage: String?
  let isLoading: Bool
  let actions: TaskDetailActions

  @State private var commentDraft = ""

  var body: some View {
    NessaScreenFrame(
      detail?.referenceTitle ?? "Task",
      detail: detail?.subtitle,
      back: actions.back
    ) {
      if let detail {
        ScrollView {
          VStack(alignment: .leading, spacing: metrics.groupGap) {
            Text(detail.title)
              .nessaFont(.pageTitle)
              .foregroundStyle(NessaColor.ink)
              .textSelection(.enabled)

            propertiesSection(detail)

            if let errorMessage { note("Not everything could be read. \(errorMessage)") }

            if let chatID = detail.leadChatID {
              NessaMainButton("Open chat", variant: .quiet, icon: .chat) {
                actions.openChat(chatID)
              }
            }

            if !detail.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
              VStack(alignment: .leading, spacing: NessaSpacing.xs) {
                NessaGroupTitle("Description")
                if detail.descriptionCut { note("The rest is on your computer.") }
                NessaCard {
                  MessageMarkdown(detail.description)
                    .nessaFont(.text)
                    .tint(MessagesStyle.link)
                    .textSelection(.enabled)
                }
              }
            }

            if !detail.activity.isEmpty || detail.earlierActivity {
              VStack(alignment: .leading, spacing: NessaSpacing.xs) {
                NessaGroupTitle("Activity", count: detail.activity.count)
                if detail.earlierActivity { note("Earlier activity is on your computer.") }
                NessaCard {
                  VStack(alignment: .leading, spacing: NessaSpacing.sm) {
                    ForEach(Array(detail.activity.enumerated()), id: \.element.id) { index, entry in
                      if index > 0 {
                        Rectangle()
                          .fill(NessaColor.hairline)
                          .frame(height: 1)
                      }
                      VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
                        HStack {
                          Text(entry.author)
                            .nessaFont(.textSemibold)
                            .foregroundStyle(NessaColor.ink)
                          Spacer()
                          Text(entry.age)
                            .nessaFont(.age)
                            .foregroundStyle(NessaColor.quietInk)
                        }
                        MessageMarkdown(entry.body)
                          .nessaFont(.secondLine)
                          .tint(MessagesStyle.link)
                      }
                    }
                  }
                }
              }
            }
          }
          .padding(.horizontal, metrics.pageMargin)
          .padding(.top, NessaSpacing.sm)
          .padding(.bottom, NessaSpacing.xl)
        }
        .scrollDismissesKeyboard(.interactively)
      } else if let errorMessage {
        NessaEmptyPlace(
          icon: .tasks,
          title: "Task unavailable",
          subtitle: errorMessage
        )
      } else if isLoading {
        ProgressView()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        NessaEmptyPlace(
          icon: .tasks,
          title: "Select a task"
        )
      }
    } foot: {
      if let detail, detail.canComment {
        HStack(spacing: NessaSpacing.xs) {
          NessaField("Add a comment", text: $commentDraft) {
            submitComment()
          }
          NessaIconButton(
            .send,
            variant: commentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              ? .quiet : .filled,
            accessibilityLabel: "Send comment",
            action: submitComment
          )
        }
        .padding(.horizontal, metrics.pageMargin)
        .padding(.vertical, NessaSpacing.xs)
        .background(NessaColor.ground)
      }
    }
  }

  private func propertiesSection(_ detail: TaskDetailValue) -> some View {
    let statuses = NessaTaskStatus.menuOrder.filter {
      $0 == detail.status || detail.moves.contains($0)
    }
    var items: [NessaPropertyItem] = [
      NessaPropertyItem(
        id: "status", label: "Status", value: detail.status.displayTitle,
        choices: detail.moves.isEmpty
          ? [] : statuses.map { .init(id: $0.rawValue, title: $0.displayTitle) },
        chosen: detail.status.rawValue
      ),
      NessaPropertyItem(
        id: "priority", label: "Priority", value: detail.priority.displayTitle,
        choices: detail.canChangePriority
          ? NessaTaskPriority.menuOrder.map { .init(id: $0.rawValue, title: $0.displayTitle) } : [],
        chosen: detail.priority.rawValue
      ),
      NessaPropertyItem(id: "project", label: "Project", value: detail.projectName),
    ]
    if !detail.labels.isEmpty {
      items.append(
        NessaPropertyItem(
          id: "labels", label: "Labels", value: detail.labels.joined(separator: ", ")))
    }
    if let agent = detail.agentName, !agent.isEmpty {
      items.append(NessaPropertyItem(id: "agent", label: "Agent", value: agent))
    }
    if let computer = detail.computerName, !computer.isEmpty {
      items.append(NessaPropertyItem(id: "computer", label: "Computer", value: computer))
    }

    return NessaPropertyList(items: items, onChoose: { item, choice in
      if item.id == "status", let status = NessaTaskStatus(rawValue: choice) {
        actions.changeStatus(status)
      } else if item.id == "priority", let priority = NessaTaskPriority(rawValue: choice) {
        actions.changePriority(priority)
      }
    })
  }

  private func note(_ words: String) -> some View {
    Text(words).nessaFont(.age).foregroundStyle(NessaColor.quietInk)
  }

  /// The words come back to the field when the computer didn't take them.
  private func submitComment() {
    let trimmed = commentDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    commentDraft = ""
    Task {
      if await !actions.postComment(trimmed), commentDraft.isEmpty { commentDraft = trimmed }
    }
  }
}

// MARK: - Previews

private let previewTaskDetail = TaskDetailValue(
  id: GatewayItemID(gateway: GatewayID(rawValue: "gw-1")!, raw: "t-42"),
  number: 42,
  title: "Rebuild Tasks and Artifacts tabs with v2 design system",
  description: "Unify task cards under NessaCard and NessaFoldingGroup, and aggregate artifacts across all projects.",
  status: .working,
  priority: .high,
  projectName: "nessa-ios",
  computerName: "Mac Studio",
  agentName: "Claude",
  leadChatID: "chat-1",
  labels: ["design"],
  moves: [.todo, .review, .done],
  canChangePriority: true,
  canComment: true,
  activity: [
    TaskActivityValue(id: "e1", author: "Claude", body: "Started working on TasksScreen.", age: "12m"),
    TaskActivityValue(id: "e2", author: "Saurav", body: "Make sure empty rings are neutral circles.", age: "4m"),
  ]
)

#Preview("TaskDetailScreen — Dark") {
  TaskDetailScreen(
    detail: previewTaskDetail,
    errorMessage: nil,
    isLoading: false,
    actions: TaskDetailActions(
      back: {}, changeStatus: { _ in }, changePriority: { _ in }, openChat: { _ in },
      postComment: { _ in true }
    )
  )
  .preferredColorScheme(.dark)
}

#Preview("TaskDetailScreen — Light") {
  TaskDetailScreen(
    detail: previewTaskDetail,
    errorMessage: nil,
    isLoading: false,
    actions: TaskDetailActions(
      back: {}, changeStatus: { _ in }, changePriority: { _ in }, openChat: { _ in },
      postComment: { _ in true }
    )
  )
  .preferredColorScheme(.light)
}
