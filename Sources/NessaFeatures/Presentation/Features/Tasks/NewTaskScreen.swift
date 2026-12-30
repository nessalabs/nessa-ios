import NessaDesignSystem
import SwiftUI

/// Pure drawing sheet for creating a new task using `NessaSheetFrame`, `NessaField`,
/// `NessaPropertyList`, and `NessaMainButton`.
struct NewTaskScreen: View {
  @Environment(\.nessaMetrics) private var metrics

  @Binding var form: NewTaskFormValue
  let isSubmitting: Bool
  let errorMessage: String?
  let onClose: () -> Void
  let onSubmit: () -> Void

  var body: some View {
    NessaSheetFrame(title: "New task", onClose: onClose) {
      ScrollView {
        VStack(alignment: .leading, spacing: metrics.groupGap) {
          VStack(alignment: .leading, spacing: NessaSpacing.xs) {
            NessaGroupTitle("Task")
            NessaField("Title", text: $form.title)
            NessaField("Description (optional)", text: $form.description)
          }

          VStack(alignment: .leading, spacing: NessaSpacing.xs) {
            NessaGroupTitle("Details")
            NessaPropertyList(
              items: properties, onChoose: { item, choice in choose(choice, for: item.id) })
          }

          if let errorMessage, !errorMessage.isEmpty {
            Text(errorMessage)
              .nessaFont(.secondLine)
              .foregroundStyle(NessaColor.removed)
          }

          NessaMainButton(
            isSubmitting ? "Creating…" : "Create task",
            variant: .primary,
            action: onSubmit
          )
          .disabled(!form.canSubmit || isSubmitting)
          .opacity(form.canSubmit && !isSubmitting ? 1 : 0.45)
        }
        .padding(metrics.pageMargin)
      }
      .scrollDismissesKeyboard(.interactively)
    }
  }

  private var selectedProjectTitle: String {
    guard let selected = form.projectID else { return "Choose a project" }
    return form.projects.first { $0.id == selected }?.title ?? "Project"
  }

  private var properties: [NessaPropertyItem] {
    [
      NessaPropertyItem(
        id: "project", label: "Project", value: selectedProjectTitle,
        choices: form.projects.count > 1
          ? form.projects.map { .init(id: $0.id.token, title: $0.title) } : [],
        chosen: form.projectID?.token
      ),
      NessaPropertyItem(
        id: "status", label: "Status", value: form.status.displayTitle,
        choices: form.statuses.count > 1
          ? form.statuses.map { .init(id: $0.rawValue, title: $0.displayTitle) } : [],
        chosen: form.status.rawValue
      ),
      NessaPropertyItem(
        id: "priority", label: "Priority", value: form.priority.displayTitle,
        choices: NessaTaskPriority.menuOrder.map { .init(id: $0.rawValue, title: $0.displayTitle) },
        chosen: form.priority.rawValue
      ),
    ]
  }

  private func choose(_ choice: String, for property: String) {
    switch property {
    case "project":
      form.projectID = form.projects.first { $0.id.token == choice }?.id
      if !form.statuses.contains(form.status) { form.status = .todo }
    case "status": form.status = NessaTaskStatus(rawValue: choice) ?? form.status
    default: form.priority = NessaTaskPriority(rawValue: choice) ?? form.priority
    }
  }
}

// MARK: - Previews

private struct NewTaskScreenPreview: View {
  @State private var form: NewTaskFormValue

  init() {
    let gw = GatewayID(rawValue: "gw-1")!
    let ios = GatewayItemID(gateway: gw, raw: "ios")
    _form = State(
      initialValue: NewTaskFormValue(
        title: "Polish Tasks empty state",
        description: "Verify empty neutral ring when no agent is assigned.",
        projectID: ios,
        status: .todo,
        priority: .medium,
        projects: [
          TaskFilterChoice(id: ios, title: "nessa-ios"),
          TaskFilterChoice(id: GatewayItemID(gateway: gw, raw: "agent"), title: "nessa-agent"),
        ]
      )
    )
  }

  var body: some View {
    NewTaskScreen(
      form: $form,
      isSubmitting: false,
      errorMessage: nil,
      onClose: {},
      onSubmit: {}
    )
    .padding(NessaSpacing.md)
    .background(NessaColor.ground)
  }
}

#Preview("NewTaskScreen — Dark") {
  NewTaskScreenPreview()
    .preferredColorScheme(.dark)
}

#Preview("NewTaskScreen — Light") {
  NewTaskScreenPreview()
    .preferredColorScheme(.light)
}
