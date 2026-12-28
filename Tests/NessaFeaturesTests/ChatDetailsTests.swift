import Foundation
import Testing

@testable import NessaFeatures

@Test func aChatSaysWhereItRunsAndWhatItMade() throws {
  let sent = #"""
    {"sessionId":"a","messages":[],"permissions":[],"truncated":false,
     "runtime":{"agent":"claude","provider":"x","model":"m","workspace":"/Users/a/nessa","modelName":"M","contextWindowTokens":1,"reasoning":true},
     "lease":{"state":"active","environment":"org_sandbox","droppedEvents":0},
     "artifacts":[{"artifactId":"art-1","version":2,"name":"plan.md","title":"Plan","mediaType":"text/markdown","size":3},{"newer":"kind"}]}
    """#
  let view = try JSONDecoder().decode(NessaConversationView.self, from: Data(sent.utf8))
  #expect(view.runtime?.workspace == "/Users/a/nessa")
  #expect(ChatLease.place(view.lease, computer: "Mac") == "Team sandbox")
  #expect(view.artifacts.map(\.title) == ["Plan"])
  // A kept view says the same without the computer.
  let kept = try JSONDecoder().decode(
    NessaConversationView.self, from: JSONEncoder().encode(view))
  #expect(kept == view)
}

@Test func aChatOnTheGatewaysOwnMachineIsNamedByThePersonsNameForIt() {
  #expect(ChatLease.place(nil, computer: "Studio") == "Studio")
  #expect(ChatLease.place(ChatLease(environment: "here"), computer: nil) == "Your computer")
  #expect(ChatLease.place(ChatLease(environment: "ssh", host: "build"), computer: "Studio") == "build")
}

@MainActor @Test func aMissingLinkIsSpokenOfOnlyAfterAWhile() async throws {
  let wait = LinkWait(notice: .milliseconds(200), patience: .milliseconds(400))
  wait.begin()
  #expect(wait.stage == .brief)
  try await until { wait.stage == .noticed }
  try await until { wait.stage == .long }
  wait.end()
  #expect(wait.stage == .brief)
  try await Task.sleep(for: .milliseconds(500))
  #expect(wait.stage == .brief)
}

@MainActor private func until(_ met: () -> Bool) async throws {
  for _ in 0..<500 where !met() { try await Task.sleep(for: .milliseconds(10)) }
  #expect(met())
}
