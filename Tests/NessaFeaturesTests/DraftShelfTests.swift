import Foundation
import Testing

@testable import NessaFeatures

@Test @MainActor func aDraftOutlivesItsScreenAndTheApp() {
  let preferences = InMemoryChatPreferences()
  let shelf = DraftShelf(preferences: preferences)
  shelf.open("k")
  let composer = ComposerDraftViewModel()
  composer.live(on: shelf, as: "chat")
  composer.text = "Half a thought"
  let photo = DraftAttachment(name: "a.png", mimeType: "image/png", data: Data([1]))
  composer.attachments = [photo]

  let again = ComposerDraftViewModel()
  again.live(on: shelf, as: "chat")
  #expect(again.text == "Half a thought")
  #expect(again.attachments == [photo])

  let relaunched = DraftShelf(preferences: preferences)
  relaunched.open("k")
  #expect(relaunched.draft("chat").text == "Half a thought")
  #expect(relaunched.draft("other").text.isEmpty)
}

@Test @MainActor func aSentMessageLeavesNoDraft() {
  let preferences = InMemoryChatPreferences()
  let shelf = DraftShelf(preferences: preferences)
  shelf.open("k")
  let composer = ComposerDraftViewModel()
  composer.live(on: shelf, as: "chat")
  composer.text = "Send me"
  composer.text = ""
  #expect(shelf.draft("chat") == .init())
  #expect(preferences.mapping(forKey: "k") == nil)
}

@Test @MainActor func wordsTypedBeforeTheComputerIsKnownAreKept() {
  let preferences = InMemoryChatPreferences()
  preferences.save(["chat": "older", "other": "kept"], forKey: "k")
  let shelf = DraftShelf(preferences: preferences)
  shelf.keep(.init(text: "newer"), for: "chat")
  shelf.open("k")
  #expect(shelf.draft("chat").text == "newer")
  #expect(shelf.draft("other").text == "kept")
  #expect(preferences.mapping(forKey: "k") == ["chat": "newer", "other": "kept"])
}

@Test @MainActor func draftsOfOneComputerStayWithIt() {
  let shelf = DraftShelf(preferences: InMemoryChatPreferences())
  shelf.open("one")
  shelf.keep(.init(text: "for one"), for: "chat")
  shelf.open("two")
  #expect(shelf.draft("chat").text.isEmpty)
  shelf.open("one")
  #expect(shelf.draft("chat").text == "for one")
}
