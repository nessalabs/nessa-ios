import Testing

@testable import NessaFeatures

private let mac = GatewayID(rawValue: "gw-1")!
private let project = GatewayItem(
  gateway: mac, value: NessaChannel(channelId: "p", name: "API", folder: "/api"))
private let threads = NessaRoute.projectThreads(project)
private let chat = NessaRoute.chat(id: GatewayItemID(gateway: mac, raw: "c"), focusComposer: false)
private let loose = NessaRoute.chat(id: GatewayItemID(gateway: mac, raw: "x"), focusComposer: false)
private let changes = NessaRoute.place(.changes(chat: "c"), on: mac)
private let file = NessaRoute.place(.changedFile(chat: "c", path: "a.swift"), on: mac)
private let projectFile = NessaRoute.place(.file(project: "p", path: "Sources/App.swift"), on: mac)
private let terminal = NessaRoute.place(.terminal("term-1"), on: mac)

private func columns(
  _ path: [NessaRoute],
  projectTab: (GatewayItemID) -> ProjectPageTab = { _ in .threads },
  remembered: (GatewayItemID, ProjectPageTab) -> NessaRoute? = { _, _ in nil }
) -> WorkspaceColumns {
  WorkspaceColumns(path, projectTab: projectTab, remembered: remembered) {
    $0.raw == "c" ? project : nil
  }
}

@Test func aChatStandsBesideItsProject() {
  let shown = columns([chat])
  #expect(shown.list == [threads])
  #expect(shown.detail == chat)
  #expect(shown.detailBack == nil)
  #expect(columns([threads, chat]).list == [threads])
}

@Test func aProjectOpensOnItsOwnChat() {
  for path in [[threads], [.channel(project)], [.channel(project), threads]] {
    let shown = columns(path)
    #expect(shown.list.last == threads)
    #expect(shown.detail == .channel(project))
    #expect(shown.listBack == nil)
  }
}

@Test func changesOpenBesideTheChatAndThenBesideAFile() {
  let beside = columns([threads, chat, changes])
  #expect(beside.list == [threads, chat, changes])
  #expect(beside.detail == chat)
  #expect(beside.listBack == [threads, chat])
  let read = columns([threads, chat, changes, file])
  #expect(read.list == [threads, chat, changes])
  #expect(read.detail == file)
  #expect(read.detailBack == nil)
  #expect(read.listBack == [threads, chat])
}

@Test func aThingOpenedFromAThingGoesBackToIt() {
  #expect(columns([threads, chat, file]).detailBack == [threads, chat])
}

@Test func aListAloneTakesTheWidthUntilARowIsChosen() {
  #expect(columns([.agents]).list == [])
  #expect(columns([.agents]).detail == .agents)
  #expect(columns([.agents, loose]).list == [.agents])
  #expect(columns([.agents, loose]).detail == loose)
}

@Test func aChatInNoProjectAndHomeStandAlone() {
  #expect(columns([loose]).list == [])
  #expect(columns([loose]).detail == loose)
  #expect(columns([]).detail == nil)
}

@Test func nonChatProjectPlacesStartEmptyInsteadOfShowingCoordinator() {
  for place: ProjectPageTab in [.files, .github, .terminals, .browser, .handoffs] {
    let shown = columns([threads], projectTab: { _ in place })
    #expect(shown.list == [threads])
    #expect(shown.detail == nil)
    #expect(shown.listBack == nil)
    #expect(shown.detailBack == nil)
  }
}

@Test func nonChatProjectPlaceRestoresRememberedDetail() {
  let shown = columns(
    [threads],
    projectTab: { _ in .files },
    remembered: { id, tab in
      id == project.id && tab == .files ? projectFile : nil
    }
  )
  #expect(shown.list == [threads])
  #expect(shown.detail == projectFile)
  #expect(shown.listBack == nil)
}

@Test func switchingProjectPlacesRestoresEachPlacesOwnDetail() {
  var paths = HomePaths()
  paths.remember(projectFile, for: project.id, tab: .files)
  paths.remember(terminal, for: project.id, tab: .terminals)

  let inFiles = columns(
    [threads],
    projectTab: { _ in .files },
    remembered: { paths.remembered(for: $0, tab: $1) }
  )
  #expect(inFiles.detail == projectFile)

  let inGitHub = columns(
    [threads],
    projectTab: { _ in .github },
    remembered: { paths.remembered(for: $0, tab: $1) }
  )
  #expect(inGitHub.detail == nil)

  let inTerminals = columns(
    [threads],
    projectTab: { _ in .terminals },
    remembered: { paths.remembered(for: $0, tab: $1) }
  )
  #expect(inTerminals.detail == terminal)
}

@Test func projectChatsTabRestoresRememberedChatOrDefaultsToCoordinator() {
  let defaultShown = columns([threads], projectTab: { _ in .threads })
  #expect(defaultShown.detail == .channel(project))

  let rememberedShown = columns(
    [threads],
    projectTab: { _ in .threads },
    remembered: { _, tab in tab == .threads ? chat : nil }
  )
  #expect(rememberedShown.detail == chat)
}
