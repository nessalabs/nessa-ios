import Foundation
import Testing

@testable import NessaFeatures

private let studio = GatewayID(rawValue: "gw-studio")!
private let macBook = GatewayID(rawValue: "gw-macbook")!
private let project = GatewayItem(
  gateway: studio, value: NessaChannel(channelId: "ch-1", name: "API", folder: "/api"))

@Test func projectPageShowsTheTasksPillOnlyWhereTasksAreOffered() {
  #expect(ProjectPageTab.tabs(tasksAvailable: true) == [.threads, .tasks, .artifacts])
  // Threads and Artifacts are always there; Tasks only where the computer offers them.
  #expect(ProjectPageTab.tabs(tasksAvailable: false) == [.threads, .artifacts])
  #expect(ProjectPageTab.allCases.map(\.title) == ["Threads", "Tasks", "Artifacts"])
}

@Test func projectPageFallsBackToThreadsWhenTasksGoAway() {
  #expect(ProjectPageTab.shown(.tasks, tasksAvailable: true) == .tasks)
  #expect(ProjectPageTab.shown(.tasks, tasksAvailable: false) == .threads)
  #expect(ProjectPageTab.shown(.threads, tasksAvailable: true) == .threads)
  #expect(ProjectPageTab.shown(.threads, tasksAvailable: false) == .threads)
  #expect(ProjectPageTab.shown(.artifacts, tasksAvailable: true) == .artifacts)
  #expect(ProjectPageTab.shown(.artifacts, tasksAvailable: false) == .artifacts)
}

@Test func theArtifactsPillDoesNotFollowTasks() {
  let path: [NessaRoute] = [.projectThreads(project)]
  #expect(!NessaRoute.showsTasks(path, chosen: [project.id: .artifacts]) { _ in true })
}

@Test func switchingProjectTabsFollowsTasksOnlyWhileTheTasksTabIsShown() {
  let path: [NessaRoute] = [.channel(project), .projectThreads(project)]
  var chosen: [GatewayItemID: ProjectPageTab] = [:]
  let offered: (GatewayID) -> Bool = { _ in true }

  // Opened on Threads: nothing followed.
  #expect(!NessaRoute.showsTasks(path, chosen: chosen, tasksAvailable: offered))
  // The Tasks tab counts as a visible task screen.
  chosen[project.id] = .tasks
  #expect(NessaRoute.showsTasks(path, chosen: chosen, tasksAvailable: offered))
  // Back to Threads stops following.
  chosen[project.id] = .threads
  #expect(!NessaRoute.showsTasks(path, chosen: chosen, tasksAvailable: offered))
}

@Test func projectTasksTabIsNotFollowedWhereTasksAreGoneOrUnderAnotherScreen() {
  let chosen = [project.id: ProjectPageTab.tasks]
  let path: [NessaRoute] = [.projectThreads(project)]
  // The computer stopped offering tasks: the page shows Threads.
  #expect(!NessaRoute.showsTasks(path, chosen: chosen) { $0 != studio })
  // A chat pushed over the Tasks tab buries it.
  let buried = path + [.chat(id: GatewayItemID(gateway: studio, raw: "c1"), focusComposer: false)]
  #expect(!NessaRoute.showsTasks(buried, chosen: chosen) { _ in true })
  // A task opened from the tab is itself a Tasks screen.
  let detail = path + [.task(GatewayItemID(gateway: studio, raw: "t1"))]
  #expect(NessaRoute.showsTasks(detail, chosen: chosen) { _ in true })
  // Another project's choice doesn't leak onto this page.
  let other = GatewayItem(
    gateway: macBook, value: NessaChannel(channelId: "ch-1", name: "API", folder: "/api"))
  #expect(!NessaRoute.showsTasks([.projectThreads(other)], chosen: chosen) { _ in true })
}

@Test func tasksScreensAreFollowedAndOtherScreensAreNot() {
  let none: [GatewayItemID: ProjectPageTab] = [:]
  #expect(NessaRoute.showsTasks([.tasks(project: nil)], chosen: none) { _ in true })
  #expect(!NessaRoute.showsTasks([], chosen: none) { _ in true })
  #expect(!NessaRoute.showsTasks([.agents], chosen: none) { _ in true })
}


@Test func projectPageTabStepsAcrossVisiblePillsAndStopsAtEnds() {
  #expect(ProjectPageTab.step(from: .threads, direction: -1, tasksAvailable: true) == nil)
  #expect(ProjectPageTab.step(from: .threads, direction: 1, tasksAvailable: true) == .tasks)
  #expect(ProjectPageTab.step(from: .tasks, direction: 1, tasksAvailable: true) == .artifacts)
  #expect(ProjectPageTab.step(from: .artifacts, direction: 1, tasksAvailable: true) == nil)
  #expect(ProjectPageTab.step(from: .artifacts, direction: -1, tasksAvailable: true) == .tasks)
  #expect(ProjectPageTab.step(from: .tasks, direction: -1, tasksAvailable: true) == .threads)

  // When Tasks is unavailable, swiping steps directly between Threads and Artifacts.
  #expect(ProjectPageTab.step(from: .threads, direction: 1, tasksAvailable: false) == .artifacts)
  #expect(ProjectPageTab.step(from: .artifacts, direction: -1, tasksAvailable: false) == .threads)
}
