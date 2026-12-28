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

private func columns(_ path: [NessaRoute]) -> WorkspaceColumns {
  WorkspaceColumns(path) { $0.raw == "c" ? project : nil }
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
