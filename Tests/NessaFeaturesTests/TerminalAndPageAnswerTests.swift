import Foundation
import Testing

@testable import NessaFeatures

/// Answers with every field the gateway's contract names, and with only the ones it requires.
@Test func aTerminalIsReadAsTheComputerWritesIt() throws {
  func read(_ json: String) throws -> NessaTerminal {
    try JSONDecoder().decode(GatewayTerminals.Summary.self, from: Data(json.utf8)).terminal
  }
  let whole = try read(
    """
    {"terminalId":"t_00000000000000000000000000000001","title":"pnpm dev","kind":"run",
    "projectId":"ch_aaaaaaaaaa","sessionId":"00000000-0000-4000-8000-000000000001",
    "ofRequestId":"r1","folder":"/work/app","shell":"/bin/zsh","runsOn":"boat",
    "startedAtMs":1000,"state":"exited","exitStatus":-2,"endedAtMs":2000,
    "programStatus":{"state":"blocked","kind":"question","progress":40,"app":"codex",
    "title":"Codex","msg":"Which one?","updatedAtMs":1500},
    "resumeCommand":"codex resume","resumedAtMs":900}
    """)
  #expect(
    whole
      == NessaTerminal(
        id: "t_00000000000000000000000000000001", title: "pnpm dev", command: true,
        project: "ch_aaaaaaaaaa", chat: "00000000-0000-4000-8000-000000000001",
        folder: "/work/app", runsOn: "boat", startedAtMs: 1000, running: false, exitStatus: -2,
        endedAtMs: 2000, status: "Which one?"))
  let least = try read(
    """
    {"terminalId":"t_00000000000000000000000000000002","title":"zsh","kind":"shell",
    "ofRequestId":"r2","folder":"/work","shell":"/bin/zsh","runsOn":"here","startedAtMs":1000,
    "state":"running","programStatus":{"state":"idle","updatedAtMs":1}}
    """)
  #expect(least.running && !least.command && least.runsOn == nil && least.status == nil)
}

@Test func aLocalPagesAnswerIsReadAsTheComputerWritesIt() throws {
  let answer = try JSONDecoder().decode(
    GatewayBrowser.Answer.self,
    from: Data(
      """
      {"status":200,"headers":[{"name":"content-type","value":"text/html"}],"size":9,
      "truncated":false,"body":"aGVsbG8=","answerId":"00000000-0000-4000-8000-000000000001"}
      """.utf8))
  #expect(answer.body == Data("hello".utf8) && answer.size == 9 && answer.answerId != nil)
  let whole = try JSONDecoder().decode(
    GatewayBrowser.Answer.self,
    from: Data(#"{"status":204,"headers":[],"size":0,"truncated":false,"body":""}"#.utf8))
  #expect(whole.body.isEmpty && whole.answerId == nil)
}
