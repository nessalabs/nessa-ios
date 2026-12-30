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
            NessaPropertyList {
              NessaPropertyRow(
                label: "Project",
                value: selectedProjectTitle,
                showsChevron: form.projects.count > 1
              ) {
                cycleProject()
              }

              Rectangle()
                .fill(NessaColor.hairline)
                .frame(height: 1)
                .padding(.leading, NessaSpacing.md)

              NessaPropertyRow(
                label: "Status",
                value: form.status.displayTitle,
                showsChevron: true
              ) {
                form.status = form.status == .todo ? .backlog : .todo
              }

              Rectangle()
                .fill(NessaColor.hairline)
                .frame(height: 1)
                .padding(.leading, NessaSpacing.md)

              NessaPropertyRow(
                label: "Priority",
                value: form.priority.displayTitle,
                showsChevron: true
              ) {
                cyclePriority()
              }
            }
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

  private func cycleProject() {
    guard !form.projects.isEmpty else { return }
    guard let current = form.projectID,
      let index = form.projects.firstIndex(where: { $0.id == current })
    else {
      form.projectID = form.projects.first?.id
      return
    }
    form.projectID = form.projects[(index + 1) % form.projects.count].id
  }

  private func cyclePriority() {
    let order = NessaTaskPriority.menuOrder
    guard let index = order.firstIndex(of: form.priority) else {
      form.priority = .medium
      return
    }
    form.priority = order[(index + 1) % order.count]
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
