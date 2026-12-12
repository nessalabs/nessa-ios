import Foundation
import Testing

@testable import NessaFeatures

private func makeTask(
  id: String,
  number: Int,
  status: NessaTaskStatus = .todo,
  priority: NessaTaskPriority = .none,
  projectID: String = NessaChannel.defaultID,
  title: String? = nil,
  labels: [String] = [],
  updatedAtMs: Double = 0
) -> NessaTask {
  NessaTask(
    id: id,
    number: number,
    projectID: projectID,
    title: title ?? "Task \(number)",
    status: status,
    priority: priority,
    labels: labels,
    createdBy: NessaTaskActor(kind: .person, id: "owner"),
    createdAtMs: 0,
    updatedAtMs: updatedAtMs
  )
}

@Test func collidingRawTaskIDsAndNumbersStayDistinctAcrossBoards() throws {
  let gwStudio = try #require(GatewayID(rawValue: "gw-studio"))
  let gwMacBook = try #require(GatewayID(rawValue: "gw-macbook"))

  // Both gateways have the exact same raw task ID "iss_12" and number #12.
  let studioTask = makeTask(
    id: "iss_12", number: 12, status: .todo, title: "Studio task", updatedAtMs: 200)
  let macBookTask = makeTask(
    id: "iss_12", number: 12, status: .todo, title: "MacBook task", updatedAtMs: 100)

  let boards = GatewayTaskBoards([
    gwStudio: NessaTaskBoard([studioTask]),
    gwMacBook: NessaTaskBoard([macBookTask]),
  ])

  let groups = boards.groups(tab: .active, filter: .all)
  #expect(groups.count == 1)
  #expect(groups[0].status == .todo)
  #expect(groups[0].tasks.count == 2)

  let ids = groups[0].tasks.map(\.id)
  #expect(ids[0] == GatewayItemID(gateway: gwStudio, raw: "iss_12"))
  #expect(ids[1] == GatewayItemID(gateway: gwMacBook, raw: "iss_12"))
  #expect(ids[0] != ids[1])
  #expect(groups[0].tasks[0].value.title == "Studio task")
  #expect(groups[0].tasks[1].value.title == "MacBook task")

  // Subscript lookup by GatewayItemID resolves each gateway's own task.
  #expect(boards[GatewayItemID(gateway: gwStudio, raw: "iss_12")]?.title == "Studio task")
  #expect(boards[GatewayItemID(gateway: gwMacBook, raw: "iss_12")]?.title == "MacBook task")

  // Searching "#12" returns both distinct items.
  let searched = boards.groups(tab: .active, query: "#12", filter: .all).flatMap(\.tasks)
  #expect(searched.count == 2)
  #expect(Set(searched.map(\.id)).count == 2)

  // Counts sum both boards.
  let counts = boards.counts(filter: .all)
  #expect(counts[.active] == 2)
  #expect(counts[.all] == 2)
}

@Test func computerFilterAppliesToGroupsAndCounts() throws {
  let gwStudio = try #require(GatewayID(rawValue: "gw-studio"))
  let gwMacBook = try #require(GatewayID(rawValue: "gw-macbook"))

  let boards = GatewayTaskBoards([
    gwStudio: NessaTaskBoard([
      makeTask(id: "iss_1", number: 1, status: .working, projectID: "ch_a", updatedAtMs: 50),
      makeTask(id: "iss_2", number: 2, status: .done, projectID: "ch_b", updatedAtMs: 40),
    ]),
    gwMacBook: NessaTaskBoard([
      makeTask(id: "iss_1", number: 1, status: .todo, projectID: "ch_a", updatedAtMs: 60),
      makeTask(id: "iss_3", number: 3, status: .backlog, projectID: "ch_a", updatedAtMs: 30),
    ]),
  ])

  // Filter to Studio only.
  let studioActive = boards.groups(tab: .active, filter: .one(gwStudio))
  #expect(studioActive.flatMap(\.tasks).map(\.gateway) == [gwStudio])
  #expect(boards.counts(filter: .one(gwStudio))[.active] == 1)
  #expect(boards.counts(filter: .one(gwStudio))[.done] == 1)
  #expect(boards.counts(filter: .one(gwStudio))[.backlog] == 0)

  // Filter to MacBook only, scoped by project.
  let macBookProject = boards.groups(
    tab: .all, projectID: "ch_a", filter: .one(gwMacBook))
  #expect(macBookProject.flatMap(\.tasks).map(\.value.number) == [1, 3])
  #expect(boards.counts(projectID: "ch_a", filter: .one(gwMacBook))[.active] == 1)
  #expect(boards.counts(projectID: "ch_a", filter: .one(gwMacBook))[.backlog] == 1)
}

@Test func sectionsGroupByComputerOnlyWhenAllAndTwoOrMoreComputers() throws {
  let gwStudio = try #require(GatewayID(rawValue: "gw-studio"))
  let gwMacBook = try #require(GatewayID(rawValue: "gw-macbook"))
  let studio = Computer(gatewayID: gwStudio, label: "Studio", kind: .mac, status: .connected)
  let macBook = Computer(gatewayID: gwMacBook, label: "MacBook", kind: .mac, status: .asleep)

  let boards = GatewayTaskBoards([
    gwStudio: NessaTaskBoard([
      makeTask(id: "iss_1", number: 1, status: .todo, priority: .urgent, updatedAtMs: 100),
      makeTask(id: "iss_2", number: 2, status: .todo, priority: .low, updatedAtMs: 90),
    ]),
    gwMacBook: NessaTaskBoard([
      makeTask(id: "iss_1", number: 1, status: .working, priority: .urgent, updatedAtMs: 80),
    ]),
  ])

  // 2+ computers with .all -> headed sections in Computers order.
  let allSections = boards.sections(
    tab: .active, computers: [macBook, studio], filter: .all)
  #expect(allSections.count == 2)
  #expect(allSections[0].headed == true)
  #expect(allSections[0].computer == macBook)
  #expect(allSections[0].groups.flatMap(\.tasks).map(\.gateway) == [gwMacBook])
  #expect(allSections[1].headed == true)
  #expect(allSections[1].computer == studio)
  #expect(allSections[1].groups.flatMap(\.tasks).map(\.gateway) == [gwStudio, gwStudio])

  // Priority filter narrows each section's tasks.
  let urgentSections = boards.sections(
    tab: .active, priority: .urgent, computers: [macBook, studio], filter: .all)
  #expect(urgentSections.map { $0.groups.flatMap(\.tasks).count } == [1, 1])

  // 2+ computers with .one(gwStudio) -> single unheaded section.
  let oneSection = boards.sections(
    tab: .active, computers: [macBook, studio], filter: .one(gwStudio))
  #expect(oneSection.count == 1)
  #expect(oneSection[0].headed == false)
  #expect(oneSection[0].computer == studio)
  #expect(oneSection[0].groups.flatMap(\.tasks).count == 2)

  // Single computer with .all -> single unheaded section.
  let singleComputer = boards.sections(
    tab: .active, computers: [studio], filter: .all)
  #expect(singleComputer.count == 1)
  #expect(singleComputer[0].headed == false)
}

@Test func taskReferenceIncludesComputerLabelOnlyWhenProvided() {
  let normal = makeTask(id: "iss_12", number: 12)
  #expect(TaskReference.text(for: normal, computerLabel: nil) == "#12")
  #expect(TaskReference.text(for: normal, computerLabel: "") == "#12")
  #expect(TaskReference.text(for: normal, computerLabel: "Studio") == "Studio · #12")

  let pending = makeTask(id: "pending-1", number: 0)
  #expect(TaskReference.text(for: pending, computerLabel: nil) == "#…")
  #expect(TaskReference.text(for: pending, computerLabel: "Studio") == "Studio · #…")
}
