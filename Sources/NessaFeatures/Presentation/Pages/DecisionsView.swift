import NessaDesignSystem
import SwiftUI

/// The Decisions inbox: every decision waiting on the person across projects and live Macs.
/// Tapping one opens its design doc; deciding moves straight on to the next.
struct DecisionsView: View {
  var gateways: GatewaysViewModel
  let onOpen: (GatewayItemID) -> Void
  /// Opens the decision pager on a decision, limited to the project filtered here, if any.
  let onInspect: (_ id: GatewayItemID, _ project: GatewayItemID?) -> Void
  /// The decision open beside the list on an opened Duo.
  var shown: GatewayItemID? = nil
  @State private var selectedProject: GatewayItemID?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  struct ProjectFilter: Identifiable {
    let id: GatewayItemID
    let title: String
  }

  var body: some View {
    let waiting = gateways.decisions
    let projects = Self.uniqueProjects(waiting)
    let listed = waiting.filter {
      guard let selectedProject else { return true }
      return $0.id.gateway == selectedProject.gateway
        && $0.source.projectID == selectedProject.raw
    }

    ScrollView {
      LazyVStack(alignment: .leading, spacing: NessaSpacing.sm) {
        if waiting.isEmpty {
          Self.emptyState
        } else {
          if projects.count > 1 {
            projectFilters(projects: projects)
          }
          ForEach(listed) { item in
            if let permission = item.permission, shown != nil {
              Button { onInspect(item.id, selectedProject) } label: {
                WaitingCard(
                  permission: permission, source: item.source,
                  agent: gateways.store(for: item.id.gateway)?.knownAgent(for: item.id.raw),
                  computerLabel: item.computerLabel, chosen: item.id == shown)
              }
              .buttonStyle(NessaPressStyle(scale: MessagesStyle.headerPressScale))
            } else if let permission = item.permission {
              DecisionQueueRow(
                permission: permission,
                source: item.source,
                computerLabel: item.computerLabel
              ) {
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
    .nessaPullToRefresh {
      await gateways.refreshAll()
    }
    .messagesScrollEdges()
    .messagesAmbientGround()
    .messagesBar(edge: .bottom) {
      ConnectionStatusBanner(store: gateways.current)
        .padding(.bottom, MessagesStyle.bottomInset)
    }
    .foregroundStyle(MessagesStyle.foreground)
    .screenBar("Decisions")
    .onChange(of: waiting.map(\.id)) {
      if let selectedProject, !projects.contains(where: { $0.id == selectedProject }) {
        self.selectedProject = nil
      }
    }
  }

  static func uniqueProjects(_ items: [GatewaysViewModel.MergedDecision]) -> [ProjectFilter] {
    var seen: Set<GatewayItemID> = []
    var nameCounts: [String: Int] = [:]
    var rawEntries: [(id: GatewayItemID, name: String, computerLabel: String?)] = []
    for item in items {
      let id = GatewayItemID(gateway: item.id.gateway, raw: item.source.projectID)
      guard seen.insert(id).inserted else { continue }
      nameCounts[item.source.projectName, default: 0] += 1
      rawEntries.append((id, item.source.projectName, item.computerLabel))
    }
    // Projects of one name are told apart by their computer, and by number on the same one.
    var titled: [String: Int] = [:]
    return rawEntries.map { entry in
      var title = entry.name
      if nameCounts[entry.name, default: 0] > 1, let mac = entry.computerLabel {
        title = "\(entry.name) · \(mac)"
      }
      titled[title, default: 0] += 1
      if let number = titled[title], number > 1 { title += " (\(number))" }
      return ProjectFilter(id: entry.id, title: title)
    }
  }

  private func projectFilters(projects: [ProjectFilter]) -> some View {
    ScrollView(.horizontal) {
      HStack(spacing: NessaSpacing.xs) {
        filterChip("All", selected: selectedProject == nil) { selectedProject = nil }
        ForEach(projects) { project in
          filterChip(project.title, selected: selectedProject == project.id) {
            selectedProject = selectedProject == project.id ? nil : project.id
          }
        }
      }
    }
    .scrollIndicators(.hidden)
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
        .frame(minHeight: MessagesStyle.chipHeight)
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
  private func waitingRow(_ item: GatewaysViewModel.MergedDecision) -> some View {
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
        if let macLabel = item.computerLabel {
          MacSourceLabel(name: macLabel)
        }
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
  let computerLabel: String?
  let onInspect: () -> Void

  var body: some View {
    Button(action: onInspect) {
      VStack(alignment: .leading, spacing: NessaSpacing.sm) {
        DecisionMetaLine(
          parts: [
            source.projectName,
            computerLabel ?? "",
            source.updatedAtMs.map { RelativeAge.short(sinceMs: $0) } ?? "",
          ],
          toolName: permission.toolName, emphasizedCategory: false)
        Text(permission.headline)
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
  var gateways: GatewaysViewModel
  /// Limits the queue to one project, as filtered in the inbox.
  let project: GatewayItemID?
  /// The decision in view, each time it moves on.
  let onShow: (GatewayItemID) -> Void
  /// Nothing waits any more.
  let onDone: () -> Void
  /// Words in a question lead to a chat on the question's gateway.
  let onFollow: (ChatAddress, GatewayID) -> Void
  let onOpenThread: (GatewayItemID) -> Void
  @State private var current: GatewayItemID
  /// The review the gateway took from here in each chat, kept out of the queue until the store
  /// drops it.
  @State private var answered: [GatewayItemID: String] = [:]
  /// The decision being answered, shown until the pager moves on though the store has already
  /// dropped it.
  @State private var answering: (id: GatewayItemID, permission: NessaPermission)?
  @State private var takenCount = 0
  /// Nothing was left to move on to. Beside Today the pager stays, and shows what its chat asks
  /// next.
  @State private var isDone = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(
    gateways: GatewaysViewModel, startID: GatewayItemID, project: GatewayItemID?,
    onShow: @escaping (GatewayItemID) -> Void, onDone: @escaping () -> Void,
    onFollow: @escaping (ChatAddress, GatewayID) -> Void,
    onOpenThread: @escaping (GatewayItemID) -> Void
  ) {
    self.gateways = gateways
    self.project = project
    self.onShow = onShow
    self.onDone = onDone
    self.onFollow = onFollow
    self.onOpenThread = onOpenThread
    _current = State(initialValue: startID)
  }

  /// The decision after `current` in the list as it stands once `current` is gone.
  static func next<ID: Equatable>(after current: ID, in list: [ID]) -> ID? {
    guard let index = list.firstIndex(of: current) else { return list.first }
    let remaining = list.filter { $0 != current }
    guard !remaining.isEmpty else { return nil }
    return index < remaining.count ? remaining[index] : remaining.first
  }

  /// Whether a chat waits only for the review taken from it, or for one not read yet.
  static func isAnswered(review: String?, taken: String?) -> Bool {
    guard let taken else { return false }
    return review == nil || review == taken
  }

  private func shown(_ id: GatewayItemID, waiting: NessaPermission?) -> NessaPermission? {
    guard let answering, answering.id == id else { return waiting }
    if isDone, let waiting, waiting.review != answering.permission.review { return waiting }
    return answering.permission
  }

  private var queue: [GatewayItemID] {
    gateways.agentsGlance.ids(.needsYou).filter { itemID in
      let review = gateways.store(for: itemID.gateway)?.waitingPermission(in: itemID.raw)?.review
      guard !Self.isAnswered(review: review, taken: answered[itemID]) else { return false }
      guard let project else { return true }
      guard itemID.gateway == project.gateway,
        let owner = gateways.store(for: itemID.gateway)
      else { return false }
      return owner.projectID(of: itemID.raw) == project.raw
    }
  }

  var body: some View {
    let queue = queue
    ZStack {
      page(current, queue: queue)
        .leadsToChats(of: gateways.store(for: current.gateway)) { onFollow($0, current.gateway) }
        .id(current)
        .transition(NessaMotion.stepOn)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .messagesAmbientGround()
    .sensoryFeedback(.success, trigger: takenCount)
    .onChange(of: current, initial: true) { _, current in onShow(current) }
  }

  @ViewBuilder private func page(_ id: GatewayItemID, queue: [GatewayItemID]) -> some View {
    if let owner = gateways.store(for: id.gateway) {
      if let permission = shown(id, waiting: owner.waitingPermission(in: id.raw)) {
        DecisionDetailView(
          permission: permission,
          source: owner.decisionSource(for: id.raw),
          background: owner.decisionBackground(for: id.raw),
          queuePosition: queue.firstIndex(of: id).map { ($0 + 1, queue.count) },
          onOpenThread: { onOpenThread(id) },
          onAnswer: { option in
            let before = queue
            answering = (id, permission)
            isDone = false
            let answer = await owner.answer(permission, option: option, in: id.raw)
            guard answer == .taken else {
              answering = nil
              return answer
            }
            takenCount += 1
            answered[id] = permission.review
            let waiting = Set(self.queue)
            // Its place in the list it was answered in says which comes next.
            if let next = Self.next(after: id, in: before.filter { $0 == id || waiting.contains($0) })
              ?? self.queue.first
            {
              withAnimation(reduceMotion ? nil : NessaMotion.step) {
                current = next
                answering = nil
              }
            } else {
              isDone = true
              onDone()
            }
            return answer
          }
        )
        // Another question in the same chat is another page, with nothing picked yet.
        .id(permission.review)
      } else {
        ScrollView { DecisionsView.emptyState }
          .padding(.horizontal, MessagesStyle.horizontal)
          .screenBar("Decisions")
      }
    } else {
      DisconnectedGatewayView()
    }
  }
}
