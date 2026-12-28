import Testing

@testable import NessaFeatures

@Test func anAskSaysFirstWhatItIsAbout() {
  #expect(
    WorkAskBar.message("  Use gray for closed \n", about: "About the artifact “Issues”:")
      == "About the artifact “Issues”:\n\nUse gray for closed")
  #expect(WorkAskBar.message(" ", about: "About this:") == "About this:")
}
