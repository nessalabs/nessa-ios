import Foundation
import Testing

@testable import NessaFeatures

private let studio = GatewayID(rawValue: "gw-studio")!
private let macBook = GatewayID(rawValue: "gw-macbook")!
private let project = GatewayItem(
  gateway: studio, value: NessaChannel(channelId: "ch-1", name: "API", folder: "/api"))

@Test func projectPageShowsOnlyWhatItsComputerOffers() {
  #expect(
    ProjectPageTab.workspaceSideTabs(work: .sample()).map(\.title) == [
      "Chats", "Files", "GitHub", "Terminal", "Browser", "Handoffs",
    ])
  #expect(ProjectPageTab.workspaceSideTabs(work: ProjectWork()) == [.threads])
  #expect(!ProjectPageTab.workspaceSideTabs(work: .sample(), linked: false).contains(.github))
}

@Test func projectPageFallsBackToChatsWhenAPageGoesAway() {
  let some: [ProjectPageTab] = [.threads, .files]
  #expect(ProjectPageTab.shown(.files, of: some) == .files)
  #expect(ProjectPageTab.shown(.github, of: some) == .threads)
  #expect(ProjectPageTab.shown(.threads, of: some) == .threads)
}

@MainActor @Test func aLinkOpensItsChatOverTheLinkSoBackReturnsThere() {
  let first = NessaRoute.chat(id: GatewayItemID(gateway: studio, raw: "c1"), focusComposer: false)
  let second = NessaRoute.chat(id: GatewayItemID(gateway: studio, raw: "c2"), focusComposer: false)
  let question = NessaRoute.place(.question(chat: "c1", review: "r1"), on: studio)
  let id = GatewayItemID(gateway: studio, raw: "c1")
  func followed(from route: NessaRoute, in path: [NessaRoute]) -> [NessaRoute] {
    let navigation = AppNavigation()
    navigation.paths[.today] = path
    navigation.follow(chat: id, from: route, in: .today, wide: false)
    return navigation.paths[.today]
  }
  // Also where the chat is open further down, or the link stands in a question it asked.
  #expect(followed(from: second, in: [first, second]) == [first, second, first])
  #expect(followed(from: question, in: [first, question]) == [first, question, first])
  // A chat linking to its own message only goes to it.
  #expect(followed(from: first, in: [second, first]) == [second, first])
}

@Test func openingAChatGoesBackToItWhenItIsAlreadyOpen() {
  let chat = GatewayItemID(gateway: studio, raw: "c1")
  let open = NessaRoute.chat(id: chat, focusComposer: true)
  let changes = NessaRoute.place(.changes(chat: "c1"), on: studio)
  let notes = NessaRoute.place(.changeNotes(chat: "c1"), on: studio)
  #expect(NessaRoute.opening(chat: chat, in: [open, changes, notes]) == [open])
  let question = NessaRoute.place(.question(chat: "c1", review: "r1"), on: studio)
  let linked = GatewayItemID(gateway: studio, raw: "c2")
  #expect(
    NessaRoute.opening(chat: linked, in: [open, question]) == [
      open, question, .chat(id: linked, focusComposer: false),
    ])
  #expect(question.isAbout(chat: chat) && !question.isAbout(chat: linked))
  let elsewhere = GatewayItemID(gateway: macBook, raw: "c1")
  #expect(
    NessaRoute.opening(chat: elsewhere, in: [open]) == [
      open, .chat(id: elsewhere, focusComposer: false),
    ])
}
