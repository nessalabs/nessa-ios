import Foundation
import NessaDesignSystem
import Testing

@testable import NessaFeatures

struct TasksArtifactsValuesTests {
  private let studio = GatewayID(rawValue: "gw-studio")!
  private let laptop = GatewayID(rawValue: "gw-laptop")!

  private func makeTask(
    id: String,
    number: Int,
    title: String = "Task",
    doing: String? = nil,
    status: NessaTaskStatus = .todo,
    priority: NessaTaskPriority = .medium,
    gateway: GatewayID? = nil,
    project: String = "ios",
    projectName: String = "nessa-ios",
    agent: String? = nil,
    updatedAtMs: Double = 1_000
  ) -> TaskCardValue {
    let gw = gateway ?? studio
    return TaskCardValue(
      id: GatewayItemID(gateway: gw, raw: id),
      number: number,
      title: title,
      doing: doing,
      status: status,
      priority: priority,
      projectID: GatewayItemID(gateway: gw, raw: project),
      projectName: projectName,
      agentName: agent,
      progress: agent != nil && status == .working ? .indeterminate : nil,
      updatedAtMs: updatedAtMs,
      isSelected: false
    )
  }

  private func makeArtifact(
    id: String,
    title: String,
    name: String? = nil,
    kind: LibraryArtifact.Kind = .document,
    version: Int = 1,
    recordedAtMs: Double
  ) -> LibraryArtifact {
    LibraryArtifact(
      id: id,
      name: name ?? "\(id).md",
      title: title,
      kind: kind,
      mediaType: "text/markdown",
      size: 2048,
      version: version,
      digest: "sha256:\(id)-\(version)",
      recordedAtMs: recordedAtMs
    )
  }

  // MARK: - Tasks Grouping & Paging

  @Test func tasksGroupByCanonicalStatusAndSortByPriorityThenRecency() {
    let done = makeTask(id: "t1", number: 1, status: .done, priority: .low, updatedAtMs: 100)
    let workingHigh = makeTask(id: "t2", number: 2, status: .working, priority: .high, updatedAtMs: 200)
    let workingUrgent = makeTask(id: "t3", number: 3, status: .working, priority: .urgent, updatedAtMs: 150)
    let workingHighNewer = makeTask(id: "t4", number: 4, status: .working, priority: .high, updatedAtMs: 300)
    let todo = makeTask(id: "t5", number: 5, status: .todo, priority: .medium, updatedAtMs: 250)

    let groups = TasksFeedBuilder.groupByStatus([done, workingHigh, workingUrgent, workingHighNewer, todo])

    #expect(groups.map(\.status) == [.working, .todo, .done])
    #expect(groups[0].tasks.map(\.id.raw) == ["t3", "t4", "t2"])
    #expect(groups[0].totalCount == 3)
    #expect(!groups[0].hasMore)
  }

  @Test func tasksGroupSupportsIncrementalPageLoading() {
    let tasks = (1...25).map { idx in
      makeTask(
        id: "t-\(idx)",
        number: idx,
        status: .todo,
        priority: .medium,
        updatedAtMs: Double(idx * 100)
      )
    }

    let firstPage = TasksFeedBuilder.groupByStatus(tasks, defaultPageSize: 10)
    #expect(firstPage.count == 1)
    #expect(firstPage[0].tasks.count == 10)
    #expect(firstPage[0].totalCount == 25)
    #expect(firstPage[0].hasMore)

    let expandedPage = TasksFeedBuilder.groupByStatus(tasks, pageLimits: [.todo: 25], defaultPageSize: 10)
    #expect(expandedPage[0].tasks.count == 25)
    #expect(!expandedPage[0].hasMore)
  }

  // MARK: - Tasks Filtering

  @Test func tasksFilterByProjectAgentPriorityAndSearchQuery() {
    let iosClaudeUrgent = makeTask(
      id: "t1", number: 10, title: "Fix Duo safe area", status: .working,
      priority: .urgent, project: "ios", projectName: "nessa-ios", agent: "Claude"
    )
    let iosCodexHigh = makeTask(
      id: "t2", number: 11, title: "Polish card radii", status: .todo,
      priority: .high, project: "ios", projectName: "nessa-ios", agent: "Codex"
    )
    let agentClaudeUrgent = makeTask(
      id: "t3", number: 12, title: "Add session agent field", status: .working,
      priority: .urgent, project: "agent", projectName: "nessa-agent", agent: "Claude"
    )
    let all = [iosClaudeUrgent, iosCodexHigh, agentClaudeUrgent]

    let byProject = TasksFeedBuilder.filter(
      all, using: TaskFilterState(projectID: GatewayItemID(gateway: studio, raw: "ios"))
    )
    #expect(byProject.map(\.id.raw) == ["t1", "t2"])

    let byAgent = TasksFeedBuilder.filter(all, using: TaskFilterState(agentName: "claude"))
    #expect(byAgent.map(\.id.raw) == ["t1", "t3"])

    let byPriority = TasksFeedBuilder.filter(all, using: TaskFilterState(priority: .high))
    #expect(byPriority.map(\.id.raw) == ["t2"])

    let combined = TasksFeedBuilder.filter(
      all,
      using: TaskFilterState(
        projectID: GatewayItemID(gateway: studio, raw: "ios"),
        agentName: "Claude",
        priority: .urgent,
        query: "duo"
      )
    )
    #expect(combined.map(\.id.raw) == ["t1"])

    let options = TasksFeedBuilder.filterOptions(from: all)
    #expect(options.projects.map(\.title) == ["nessa-agent", "nessa-ios"])
    #expect(options.agents == ["Claude", "Codex"])
    #expect(options.priorities == [.urgent, .high])
  }

  // MARK: - Cross-Project Artifacts Aggregation

  @Test func artifactsMergeAcrossProjectsAndGatewaysSortedNewestFirst() {
    let sources: [ArtifactsAggregator.SourceResult] = [
      .init(
        gateway: studio,
        projectID: "ios",
        projectName: "nessa-ios",
        items: [
          makeArtifact(id: "a1", title: "Old Spec", recordedAtMs: 1_000),
          makeArtifact(id: "a2", title: "Newest Dashboard", kind: .dashboard, recordedAtMs: 5_000),
        ]
      ),
      .init(
        gateway: laptop,
        projectID: "agent",
        projectName: "nessa-agent",
        items: [
          makeArtifact(id: "a3", title: "Middle Report", recordedAtMs: 3_000),
        ]
      ),
      .init(
        gateway: studio,
        projectID: nil,
        projectName: "Not in a project",
        items: [
          makeArtifact(id: "a4", title: "Scratch Image", kind: .image, recordedAtMs: 4_000),
        ]
      ),
    ]

    let selected = GatewayItemID(gateway: studio, raw: "a4")
    let merged = ArtifactsAggregator.merge(sources, selectedID: selected, formatAge: { _ in "now" })

    #expect(merged.map(\.artifactID) == ["a2", "a4", "a3", "a1"])
    #expect(merged[0].projectName == "nessa-ios")
    #expect(merged[1].projectID == nil)
    #expect(merged[1].isSelected)
    #expect(!merged[0].isSelected)
  }

  @Test func artifactsDeduplicatePreferringNewerTimestampVersionAndNamedProject() {
    let sources: [ArtifactsAggregator.SourceResult] = [
      .init(
        gateway: studio,
        projectID: nil,
        projectName: "Not in a project",
        items: [
          makeArtifact(id: "dup-time", title: "Older Copy", version: 1, recordedAtMs: 1_000),
          makeArtifact(id: "dup-project", title: "Same Time", version: 2, recordedAtMs: 2_000),
        ]
      ),
      .init(
        gateway: studio,
        projectID: "ios",
        projectName: "nessa-ios",
        items: [
          makeArtifact(id: "dup-time", title: "Newer Copy", version: 2, recordedAtMs: 3_000),
          makeArtifact(id: "dup-project", title: "Same Time", version: 2, recordedAtMs: 2_000),
        ]
      ),
      // Same raw ID on a different gateway is NOT a duplicate.
      .init(
        gateway: laptop,
        projectID: "ios",
        projectName: "nessa-ios",
        items: [
          makeArtifact(id: "dup-time", title: "Laptop Copy", version: 1, recordedAtMs: 2_500),
        ]
      ),
    ]

    let merged = ArtifactsAggregator.merge(sources, formatAge: { _ in "now" })
    #expect(merged.count == 3)
    #expect(merged[0].title == "Newer Copy")
    #expect(merged[0].gateway == studio)
    #expect(merged[1].title == "Laptop Copy")
    #expect(merged[1].gateway == laptop)
    #expect(merged[2].artifactID == "dup-project")
    #expect(merged[2].projectID == "ios")
    #expect(merged[2].projectName == "nessa-ios")
  }

  @Test func artifactsFilterByKindBucketAndSearchQuery() {
    let sources: [ArtifactsAggregator.SourceResult] = [
      .init(
        gateway: studio,
        projectID: "ios",
        projectName: "nessa-ios",
        items: [
          makeArtifact(id: "doc", title: "Design Brief", kind: .document, recordedAtMs: 3_000),
          makeArtifact(id: "img", title: "Duo Screenshot", kind: .image, recordedAtMs: 2_000),
          makeArtifact(id: "dash", title: "Build Dashboard", kind: .dashboard, recordedAtMs: 1_000),
        ]
      ),
    ]

    let docs = ArtifactsAggregator.merge(sources, filter: ArtifactListFilter(kind: "Docs"), formatAge: { _ in "now" })
    #expect(docs.map(\.artifactID) == ["doc"])

    let pages = ArtifactsAggregator.merge(sources, filter: ArtifactListFilter(kind: "Pages"), formatAge: { _ in "now" })
    #expect(pages.map(\.artifactID) == ["dash"])

    let searched = ArtifactsAggregator.merge(sources, query: "duo", formatAge: { _ in "now" })
    #expect(searched.map(\.artifactID) == ["img"])
  }

  @Test func artifactsFilterByOneProjectOfOneComputer() {
    func source(_ gateway: GatewayID, _ project: String?, _ name: String, _ item: String)
      -> ArtifactsAggregator.SourceResult
    {
      .init(
        gateway: gateway, projectID: project, projectName: name,
        items: [makeArtifact(id: item, title: item, recordedAtMs: 1_000)])
    }
    let sources = [
      source(studio, nil, "Not in a project", "loose"),
      source(studio, "web", "Website", "studio-page"),
      source(laptop, "ios", "iPhone app", "laptop-brief"),
      .init(gateway: studio, projectID: "empty", projectName: "Empty", items: []),
    ]

    let projects = ArtifactsAggregator.projects(in: sources)
    #expect(projects.map(\.title) == ["iPhone app", "Website", "Not in a project"])
    for (project, item) in zip(projects, ["laptop-brief", "studio-page", "loose"]) {
      let shown = ArtifactsAggregator.merge(
        sources, filter: ArtifactListFilter(project: project.id), formatAge: { _ in "now" })
      #expect(shown.map(\.artifactID) == [item])
    }
  }

  @Test func theTasksPageSaysWhatItCouldNotRead() {
    typealias Phase = TasksViewModel.Phase
    let live = (connected: true, phase: Phase.live)
    #expect(TasksReach.of([live, live]) == .all)
    #expect(TasksReach.of([live, (connected: true, phase: .loading)]) == .loading)
    #expect(TasksReach.of([live, (connected: true, phase: .offline("Away"))]) == .partly("Away"))
    #expect(TasksReach.of([(connected: false, phase: .live)]) == .partly(TaskCopy.disconnected))
    #expect(TasksReach.of([(connected: true, phase: .unsupported)]) == .partly(TaskCopy.unsupported))
    // One that was never reached was never read.
    #expect(TasksReach.of([live, (connected: false, phase: .idle)]) == .partly(TaskCopy.disconnected))
    // A computer without tasks doesn't stand in the way of one that has them.
    #expect(TasksReach.of([live, (connected: true, phase: .unsupported)]) == .all)
  }

  @Test func aNewTaskStartsWhereItsComputerLetsItStart() {
    let project = GatewayItemID(gateway: studio, raw: "ios")
    #expect(NewTaskFormValue(projectID: project).statuses == [.todo])
    #expect(NewTaskFormValue(projectID: project, backlogComputers: [laptop]).statuses == [.todo])
    #expect(
      NewTaskFormValue(projectID: project, backlogComputers: [studio]).statuses
        == [.todo, .backlog])
  }

  @Test func aNewTaskStartsInTheProjectShownOrOnTheComputerLastUsed() {
    let ids = [studio, laptop].flatMap { gateway in
      [NessaChannel.defaultID, "ios"].map { GatewayItemID(gateway: gateway, raw: $0) }
    }
    let projects = ids.map { TaskFilterChoice(id: $0, title: $0.raw) }
    func start(_ filtered: GatewayItemID?, _ lastUsed: GatewayID?) -> GatewayItemID? {
      NewTaskFormValue.starting(among: projects, filtered: filtered, lastUsed: lastUsed)
    }
    #expect(start(nil, nil) == ids[1])
    #expect(start(nil, laptop) == ids[3])
    #expect(start(ids[0], laptop) == ids[0])
    // Filtered to a project that takes no tasks.
    #expect(start(GatewayItemID(gateway: studio, raw: "gone"), nil) == ids[1])
    #expect(NewTaskFormValue.starting(among: [], filtered: nil, lastUsed: studio) == nil)
  }
}
