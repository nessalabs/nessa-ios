import NessaDesignSystem
import SwiftUI

/// The Decisions inbox: every decision waiting on the person across projects.
/// Tapping one opens its design doc; deciding moves straight on to the next.
struct DecisionsView: View {
  var store: MessagesViewModel
  let onOpen: (String) -> Void
  /// Opens the decision pager on a decision, limited to the project filtered here, if any.
  let onInspect: (_ id: String, _ project: String?) -> Void
  @State private var selectedProject: String?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// One waiting chat, resolved once per render instead of once per field.
  private struct Item: Identifiable {
    let id: String
    let permission: NessaPermission?
    let source: DecisionSource
  }

  var body: some View {
    let waiting = store.agentsGlance.ids(.needsYou).map {
      Item(id: $0, permission: store.waitingPermission(in: $0), source: store.decisionSource(for: $0))
    }
    let projects = Self.uniqueProjects(waiting)
    let shown = waiting.filter { selectedProject == nil || $0.source.projectName == selectedProject }

    ScrollView {
      LazyVStack(alignment: .leading, spacing: NessaSpacing.sm) {
        if waiting.isEmpty {
          Self.emptyState
        } else {
          header(total: waiting.count, projects: projects)
          ForEach(shown) { item in
            if let permission = item.permission {
              DecisionQueueRow(permission: permission, source: item.source) {
                onInspect(item.id, selectedProject)
              }
            } else {
              waitingRow(item)
            }
          }
        }
      }
      .padding(.horizontal, MessagesStyle.horizontal)
      .padding(.top, NessaSpacing.xs)
      .padding(.bottom, NessaSpacing.xl)
    }
    .refreshable {
      guard store.connected else { return await store.reconnectLinked() }
      do { try await store.refreshList() } catch { store.error = error.localizedDescription }
    }
    .messagesScrollEdges()
    .messagesAmbientGround()
    .messagesBar(edge: .bottom) {
      ConnectionStatusBanner(store: store)
        .padding(.bottom, MessagesStyle.bottomInset)
    }
    .foregroundStyle(MessagesStyle.foreground)
    .navigationTitle("Decisions")
    .nessaInlineNavigationTitle()
    .toolbar { BarTitle("Decisions") }
    .onChange(of: waiting.map(\.id)) {
      if let selectedProject, !projects.contains(selectedProject) { self.selectedProject = nil }
    }
  }

  private static func uniqueProjects(_ items: [Item]) -> [String] {
    var seen: Set<String> = []
    return items.map(\.source.projectName).filter { seen.insert($0).inserted }
  }

  private func header(total: Int, projects: [String]) -> some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      Text(total == 1 ? "1 decision waiting on you" : "\(total) decisions waiting on you")
        .font(MessagesStyle.caption)
        .foregroundStyle(MessagesStyle.secondary)
      if projects.count > 1 {
        ScrollView(.horizontal) {
          HStack(spacing: NessaSpacing.xs) {
            filterChip("All", selected: selectedProject == nil) { selectedProject = nil }
            ForEach(projects, id: \.self) { project in
              filterChip(project, selected: selectedProject == project) {
                selectedProject = selectedProject == project ? nil : project
              }
            }
          }
        }
        .scrollIndicators(.hidden)
      }
    }
    .padding(.bottom, NessaSpacing.xs)
  }

  private func filterChip(_ title: String, selected: Bool, action: @escaping () -> Void)
    -> some View
  {
    Button {
      withAnimation(reduceMotion ? nil : NessaMotion.standard()) { action() }
    } label: {
      Text(title)
        .font(MessagesStyle.preview.weight(selected ? .semibold : .regular))
        .padding(.horizontal, MessagesStyle.chipInset)
        .frame(height: MessagesStyle.chipHeight)
        .foregroundStyle(selected ? MessagesStyle.background : MessagesStyle.foreground)
        .background(selected ? MessagesStyle.foreground : NessaColor.card, in: Capsule())
        .overlay(Capsule().stroke(NessaColor.hairline, lineWidth: selected ? 0 : 1))
    }
    .buttonStyle(.nessaPress)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  fileprivate static var emptyState: some View {
    VStack(spacing: NessaSpacing.sm) {
      Image(systemName: "checkmark.circle")
        .font(PairingStyle.stageIconFont)
        .foregroundStyle(MessagesStyle.secondary)
      Text("All caught up")
        .font(MessagesStyle.title)
        .foregroundStyle(MessagesStyle.foreground)
      Text("When an agent needs your input or approval, its context and options will appear here.")
        .font(MessagesStyle.body)
        .foregroundStyle(MessagesStyle.secondary)
        .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity)
    .padding(PairingStyle.stageCardPadding)
    .nessaCard()
    .padding(.top, NessaSpacing.md)
  }

  /// A chat waiting on the person whose decision hasn't loaded yet: opens the chat.
  private func waitingRow(_ item: Item) -> some View {
    Button { onOpen(item.id) } label: {
      HStack(spacing: MessagesStyle.agentsRowGap) {
        WaitingMark()
        VStack(alignment: .leading, spacing: MessagesStyle.rowLineGap) {
          Text(item.source.chatName)
            .font(MessagesStyle.sidebarRow.weight(.semibold))
            .lineLimit(1)
          Text("Waiting for your decision")
            .font(MessagesStyle.preview)
            .foregroundStyle(MessagesStyle.secondary)
            .lineLimit(1)
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.right")
          .font(MessagesStyle.smallIcon)
          .foregroundStyle(MessagesStyle.separator)
      }
      .padding(NessaSpacing.md)
      .frame(maxWidth: .infinity, alignment: .leading)
      .nessaCard()
    }
    .buttonStyle(.nessaPress)
  }
}

/// A decision in the queue: project and age, the question, a short preview,
/// and which chat it came from.
private struct DecisionQueueRow: View {
  let permission: NessaPermission
  let source: DecisionSource
  let onInspect: () -> Void

  var body: some View {
    Button(action: onInspect) {
      VStack(alignment: .leading, spacing: NessaSpacing.sm) {
        DecisionMetaLine(
          parts: [source.projectName, source.updatedAtMs.map { RelativeAge.short(sinceMs: $0) } ?? ""],
          toolName: permission.toolName, emphasizedCategory: false)
        Text(permission.title)
          .font(MessagesStyle.title)
          .foregroundStyle(MessagesStyle.foreground)
          .multilineTextAlignment(.leading)
          .fixedSize(horizontal: false, vertical: true)
        if let preview = source.preview {
          Text(preview)
            .font(MessagesStyle.preview)
            .foregroundStyle(MessagesStyle.secondary)
            .multilineTextAlignment(.leading)
            .lineLimit(3)
        }
        DecisionFooter(leading: source.chatName, optionCount: permission.options.count)
          .padding(.top, NessaSpacing.xxs)
      }
      .padding(NessaSpacing.md)
      .frame(maxWidth: .infinity, alignment: .leading)
      .nessaCard()
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
  }
}

/// Steps through the queue one decision doc at a time. Answering slides the next
/// waiting decision in from the trailing edge; answering the last one goes back.
struct DecisionPager: View {
  var store: MessagesViewModel
  /// Limits the queue to one project, as filtered in the inbox.
  let project: String?
  let onOpenThread: (String) -> Void
  @State private var current: String
  /// Decisions answered here. An answer reaches the gateway after the pager has moved on,
  /// so until the store drops them they are kept out of the queue and never shown again.
  @State private var answered: Set<String> = []
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(
    store: MessagesViewModel, startID: String, project: String?,
    onOpenThread: @escaping (String) -> Void
  ) {
    self.store = store
    self.project = project
    self.onOpenThread = onOpenThread
    _current = State(initialValue: startID)
  }

  private static let advance = AnyTransition.asymmetric(
    insertion: .move(edge: .trailing).combined(with: .opacity),
    removal: .move(edge: .leading).combined(with: .opacity))

  /// The decision after `current` in the list as it stands once `current` is gone.
  static func next(after current: String, in list: [String]) -> String? {
    guard let index = list.firstIndex(of: current) else { return list.first }
    let remaining = list.filter { $0 != current }
    guard !remaining.isEmpty else { return nil }
    return index < remaining.count ? remaining[index] : remaining.first
  }

  var body: some View {
    let queue = store.agentsGlance.ids(.needsYou).filter {
      !answered.contains($0)
        && (project == nil || (store.projectName(of: $0) ?? "General") == project)
    }
    ZStack {
      page(current, queue: queue)
        .id(current)
        .transition(Self.advance)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .messagesAmbientGround()
    .sensoryFeedback(.success, trigger: answered.count)
  }

  @ViewBuilder private func page(_ id: String, queue: [String]) -> some View {
    if let permission = store.waitingPermission(in: id) {
      DecisionDetailView(
        permission: permission,
        source: store.decisionSource(for: id),
        background: store.decisionBackground(for: id),
        queuePosition: queue.firstIndex(of: id).map { ($0 + 1, queue.count) },
        onOpenThread: { onOpenThread(id) },
        onAnswer: { option in
          let next = Self.next(after: id, in: queue)
          answered.insert(id)
          Task { await store.answer(permission, option: option, in: id) }
          if let next {
            withAnimation(reduceMotion ? nil : NessaMotion.enter) { current = next }
          } else {
            dismiss()
          }
        }
      )
    } else {
      ScrollView { DecisionsView.emptyState }
        .padding(.horizontal, MessagesStyle.horizontal)
        .navigationTitle("Decisions")
        .nessaInlineNavigationTitle()
        .toolbar { BarTitle("Decisions") }
    }
  }
}
