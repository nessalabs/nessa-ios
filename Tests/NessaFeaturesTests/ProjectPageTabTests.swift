import Foundation
import Testing

@testable import NessaFeatures

private let studio = GatewayID(rawValue: "gw-studio")!
private let macBook = GatewayID(rawValue: "gw-macbook")!
private let project = GatewayItem(
  gateway: studio, value: NessaChannel(channelId: "ch-1", name: "API", folder: "/api"))

@Test func projectPageShowsOnlyWhatItsComputerOffers() {
  #expect(
    ProjectPageTab.tabs(tasksAvailable: true, work: .sample()).map(\.title) == [
      "Chats", "Tasks", "Files", "GitHub", "Artifacts", "Terminal", "Browser", "Handoffs",
    ])
  #expect(!ProjectPageTab.tabs(tasksAvailable: false, work: .sample()).contains(.tasks))
  #expect(ProjectPageTab.tabs(tasksAvailable: true, work: ProjectWork()) == [.threads, .tasks])
  #expect(
    !ProjectPageTab.tabs(tasksAvailable: true, work: .sample(), linked: false).contains(.github))
}

@Test func projectPageFallsBackToChatsWhenAPageGoesAway() {
  let some: [ProjectPageTab] = [.threads, .files]
  #expect(ProjectPageTab.shown(.files, of: some) == .files)
  #expect(ProjectPageTab.shown(.tasks, of: some) == .threads)
  #expect(ProjectPageTab.shown(.threads, of: some) == .threads)
}

@Test func openingAChatGoesBackToItWhenItIsAlreadyOpen() {
  let chat = GatewayItemID(gateway: studio, raw: "c1")
  let open = NessaRoute.chat(id: chat, focusComposer: true)
  let changes = NessaRoute.place(.changes(chat: "c1"), on: studio)
  let notes = NessaRoute.place(.changeNotes(chat: "c1"), on: studio)
  #expect(NessaRoute.opening(chat: chat, in: [open, changes, notes]) == [open])
  let elsewhere = GatewayItemID(gateway: macBook, raw: "c1")
  #expect(
    NessaRoute.opening(chat: elsewhere, in: [open]) == [
      open, .chat(id: elsewhere, focusComposer: false),
    ])
}

@Test func theArtifactsTabDoesNotFollowTasks() {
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
