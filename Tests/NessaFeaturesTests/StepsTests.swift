import Foundation
import Testing

@testable import NessaFeatures

private func tool(
  _ id: String, _ kind: String, _ title: String = "", status: String = "completed",
  input: String = "", details: String = "", from: Double? = nil, to: Double? = nil,
  changes: [NessaTool.Change]? = nil, mcp: NessaTool.MCP? = nil
) -> NessaTool {
  NessaTool(
    executionId: "t", toolId: id, title: title, kind: kind, status: status, details: details,
    input: input, mcp: mcp, startedAtMs: from, endedAtMs: to, changes: changes)
}
private func said(_ offset: Int, _ text: String, _ message: String = "m") -> NessaPart {
  NessaPart(offset: offset, kind: "text", text: text, messageId: message)
}
private func called(_ offset: Int, _ id: String) -> NessaPart {
  NessaPart(offset: offset, kind: "tool", text: "", messageId: nil, toolId: id)
}
private func turn(_ parts: [NessaPart], _ tools: [NessaTool], status: String = "completed")
  -> NessaTurn
{
  var turn = NessaTurn(
    executionId: "t", userText: "Go", status: status, error: nil, parts: parts)
  turn.tools = tools
  return turn
}

@Test func stepsStandBetweenWhatTheAgentSaid() {
  let turn = turn(
    [said(0, "Looking."), called(1, "a"), called(2, "b"), said(3, "Done.", "n"), called(4, "c")],
    [
      tool("a", "search", input: #"{"pattern":"SplitView"}"#),
      tool("b", "execute", input: #"{"command":"pnpm test"}"#),
      tool("c", "edit", input: #"{"file_path":"/w/src/panes.css"}"#),
    ])
  let shape = turn.entries.map { entry in
    switch entry {
    case .message(let fragment): fragment.text
    case .steps(let run): run.summary
    case .joined(let message): message.userText
    }
  }
  #expect(shape == ["Looking.", "Ran 2 tools", "Done.", "Edited panes.css"])
  #expect(turn.displayBubbles.map(\.text) == ["Looking.", "Done."])
}

@Test func spacingAndThoughtsBetweenStepsDoNotPartThem() {
  let turn = turn(
    [
      called(0, "a"), said(1, "\n "), NessaPart(offset: 2, kind: "thought", text: "Hm", messageId: nil),
      called(3, "b"),
    ], [tool("a", "execute", "one"), tool("b", "execute", "two")])
  #expect(turn.entries.map(\.id) == ["steps:t:0"])
  #expect(turn.runs[0].steps.map(\.words) == ["one", "two"])
}

@Test func aCallTheViewLeftOutAndTheCallThatSetsThePlanAreNoSteps() {
  let turn = turn(
    [called(0, "gone"), called(1, "plan")],
    [tool("plan", "other", mcp: .init(server: "nessa-agents", tool: "update_plan"))])
  #expect(turn.entries.isEmpty)
  #expect(!turn.showsSomething(messages: 0, retrying: false))
}

@Test func filesReadOneAfterAnotherAreOneStep() {
  let read = (0..<4).map {
    tool("\($0)", "read", input: #"{"file_path":"src/\#($0).ts"}"#, from: Double($0) * 500, to: Double($0) * 500 + 500)
  }
  let steps = ChatStep.steps(read + [tool("x", "read", status: "failed", input: #"{"path":"no.ts"}"#)], ended: true)
  #expect(steps.map(\.words) == ["Read 4 files", "Read no.ts, failed"])
  #expect(steps[0].duration == 2)
  #expect(ChatStep.steps([read[0], read[0]], ended: true)[0].words == "Read 0.ts")
}

@Test func aStepStillRunningWhenItsTurnEndedWasStopped() {
  let running = tool("a", "edit", status: "running", from: 1, changes: [.init(path: "a/b.ts", after: "x")])
  #expect(ChatStep.steps([running], ended: false)[0].words == "Editing b.ts")
  #expect(ChatStep.steps([running], ended: true)[0].words == "Edited b.ts, stopped")
  var background = running
  background.backgroundTaskId = "1"
  #expect(ChatStep.steps([background], ended: true)[0].state == .running)
}

@Test func stepsAreSaidInPlainWords() {
  func words(_ tool: NessaTool) -> String { StepWords.of(tool, running: false) }
  #expect(words(tool("a", "execute", input: #"{"command":["bash","-lc","ls -la\npwd"]}"#)) == "Ran ls -la…")
  #expect(words(tool("a", "execute", input: #"{"command":"x","description":"Run the pane tests"}"#)) == "Run the pane tests")
  #expect(words(tool("a", "fetch", input: #"{"url":"https://react.dev/learn"}"#)) == "Opened react.dev")
  #expect(words(tool("a", "other", "mcp__linear__create_issue")) == "Used create issue in linear")
  #expect(words(tool("a", "", "`git status`")) == "git status")
  #expect(words(tool("a", "")) == "Used a tool")
  let nested = #"{"server":"nessa","tool":"shell","arguments":{"command":"ls","reason":"List the files"}}"#
  #expect(words(tool("a", "execute", input: nested)) == "List the files")
}

@Test func outputLosesATerminalsColoursAndAnEditShowsItsChangesInstead() {
  let run = tool("a", "execute", details: "\u{1B}[32m✓\u{1B}[0m passed\n")
  #expect(ChatStep.steps([run], ended: true)[0].output == "✓ passed")
  let edit = tool("b", "edit", details: "diff", changes: [.init(path: "a", before: "1", after: "2")])
  let step = ChatStep.steps([edit], ended: true)[0]
  #expect(step.output == nil)
  #expect(step.opens)
}

@Test func aViewGivesEachTurnItsCallsAndASavedOneReadsBackTheSame() throws {
  let json = #"""
    {"sessionId":"c","messages":[
      {"turnId":"t","userText":"Go","status":"running","parts":[
        {"offset":0,"kind":"tool","text":"","toolId":"a"}]}],
     "permissions":[],"truncated":false,"earlier":false,
     "tools":[{"turnId":"t","toolId":"a","title":"Read","kind":"read","status":"running",
       "details":"","input":"{\"path\":\"a.ts\"}","startedAtMs":10}],
     "plan":{"version":"t/p","turnId":"t","running":true,"steps":[
       {"text":"One","status":"done"},{"text":"Two","status":"in_progress"},{"text":"Three","status":"pending"}]},
     "questions":[{"questionSetId":"q","message":"Which"}]}
    """#
  let view = try JSONDecoder().decode(NessaConversationView.self, from: Data(json.utf8))
  #expect(view.messages[0].runs.first?.running?.words == "Reading a.ts")
  #expect(view.plan?.current?.text == "Two")
  #expect(view.plan?.settled == 1)
  #expect(view.questions.map(\.question) == ["q"])
  let again = try JSONDecoder().decode(
    NessaConversationView.self, from: try JSONEncoder().encode(view))
  #expect(again == view)
}

@Test func aTurnReadInTwoPiecesKeepsTheCallsOfBoth() {
  let older = turn([called(0, "a")], [tool("a", "execute", "one")])
  var newer = turn([called(1, "b")], [tool("b", "execute", "two")])
  newer.startsAt = NessaPartPosition(part: 1, byte: 0)
  let whole = EarlierTurns.joined([older], [newer])
  #expect(whole.count == 1)
  #expect(whole[0].runs[0].steps.map(\.words) == ["one", "two"])
}

private func review(
  _ tool: String, _ arguments: String, options: [NessaPermission.Option] = []
) -> NessaPermission {
  NessaPermission(
    review: "r", executionId: "t", permissionId: "p", title: "Tool", toolName: tool,
    argumentsJson: arguments, options: options)
}

@Test func aCommandIsShownExactlyAndNothingBesideItIsLeftOut() {
  let request = ApprovalRequest(
    review("Bash", #"{"command":"rm -rf build","description":"Clean up","timeout":5000}"#))
  #expect(request.title == "Run this command?")
  #expect(request.detail == "Clean up")
  #expect(request.subject == .command("rm -rf build"))
  #expect(request.fields.map(\.name) == ["timeout"])
  #expect(request.fields.map(\.value) == ["5000"])
}

@Test func charactersThatHideWhatIsAskedAreSpelledOut() {
  let request = ApprovalRequest(review("Bash", "{\"command\":\"echo \u{202E}hi\"}"))
  #expect(request.subject == .command("echo ⟨U+202E⟩hi"))
}

@Test func anEditShowsItsLinesAndAWriteItsText() {
  let edit = ApprovalRequest(
    review("Edit", #"{"file_path":"src/a.ts","old_string":"1","new_string":"2","replace_all":true}"#))
  #expect(edit.title == "Change a.ts?")
  #expect(edit.detail == "src/a.ts")
  #expect(edit.subject == .change(.init(path: "src/a.ts", before: "1", after: "2")))
  #expect(edit.fields.map(\.name) == ["replace_all"])
  #expect(ApprovalRequest(review("Write", #"{"file_path":"a.ts","content":""}"#)).title == "Write a.ts?")
}

@Test func whatHasNoShapeOfItsOwnIsListedByName() {
  let request = ApprovalRequest(
    review("mcp__linear__create_issue", #"{"title":"Bug","labels":["a","b"]}"#))
  #expect(request.title == "Use create issue in linear?")
  #expect(request.subject == .none)
  #expect(request.fields.map(\.value) == [#"["a","b"]"#, "Bug"])
  #expect(ApprovalRequest(review("shell", "pnpm test")).subject == .command("pnpm test"))
}

@Test func aPushNamesItsCommitsAndWhereTheyGo() throws {
  var permission = review("Bash", #"{"command":"git push origin split-panes"}"#)
  permission.push = try JSONDecoder().decode(
    NessaPermission.Push.self,
    from: Data(
      #"""
      {"remote":"origin","branch":"split-panes",
       "commits":[{"id":"4f1c2ab990000000000000000000000000000000","title":"Cap the panes at four"}],"more":2}
      """#.utf8))
  let request = ApprovalRequest(permission)
  #expect(request.title == "Push 3 commits to origin?")
  // The same words wherever the push is listed.
  #expect(permission.headline == request.title)
  #expect(NessaDecision.from(permission: permission, fallbackBackground: nil).question == request.title)
  #expect(request.detail == "To the branch split-panes.")
  #expect(request.subject == .command("git push origin split-panes"))
  #expect(request.commits.map(\.short) == ["4f1c2ab"])
  #expect(request.moreCommits == 2)
}

@Test func aPushIsReadAsTheServerTellsIt() throws {
  let request = try answered(
    "Bash",
    #""push":{"remote":"origin","branch":"feature","commits":[{"id":"aaaaaaaaaa","title":"One"}],"more":0}"#)
  #expect(request.title == "Push 1 commit to origin?")
  #expect(request.commits.map(\.title) == ["One"])
}

@Test func theNarrowestAnswersLeadAndRememberedOnesStandApart() {
  let options = [
    NessaPermission.Option(id: "always", label: "Always", effect: "allow", remembers: true),
    NessaPermission.Option(id: "once", label: "Yes", effect: "allow", remembers: false),
    NessaPermission.Option(id: "no", label: "No", effect: "deny", remembers: false),
  ]
  let request = ApprovalRequest(review("Bash", "{}", options: options))
  #expect(request.allow?.id == "once")
  #expect(request.deny?.id == "no")
  #expect(request.others.map(\.id) == ["always"])
}

/// A review as the server writes it, with `more` of its optional fields.
private func answered(_ tool: String, _ more: String) throws -> ApprovalRequest {
  let json = #"""
    {"reviewId":"0123456789abcdef0123456789abcdef","turnId":"e1","permissionId":"app-1",
     "toolId":"t1","title":"An agent asks","toolName":"\#(tool)","argumentsJson":"{\"tool\":\"x\"}",
     "options":[{"id":"allow","label":"Allow once","effect":"allow","remembers":false},
       {"id":"deny","label":"Deny","effect":"deny","remembers":false}],
     "origin":{"kind":"mcpApp","server":"nessa-agents","tool":"\#(tool)"},"ask":"tool",\#(more)}
    """#
  return ApprovalRequest(try JSONDecoder().decode(NessaPermission.self, from: Data(json.utf8)))
}

@Test func aPageToPublishSaysWhoCanOpenItAndWhatChanges() throws {
  let page = try answered(
    "publish_page",
    #"""
    "publish":{"artifactId":"00000000000000000000000000000000","version":4,"title":"Trip planner",
      "kind":"app","access":"public","together":true,"pageId":"page_1",
      "url":"https://trip-planner-sam.nessa.page","takenDown":true,"note":"Added a packing list"}
    """#)
  #expect(page.title == "Update Trip planner?")
  #expect(
    page.detail
      == "The page is down now. Version 4 puts it back up. Everyone can open it and use it together, at https://trip-planner-sam.nessa.page.\nAdded a packing list"
  )
  #expect(page.fields.isEmpty)
  let new = try answered(
    "publish_page",
    #"""
    "publish":{"artifactId":"00000000000000000000000000000000","version":1,"title":"Notes",
      "kind":"doc","access":"link","together":false,"takenDown":false}
    """#)
  #expect(new.title == "Publish Notes?")
  #expect(new.detail == "Anyone with the link can read it.")
}

@Test func theBrowserAsksNameEveryTabTheyWouldSee() throws {
  let tabs = try answered(
    "browser_tabs",
    #"""
    "browser":{"tool":"browser_tabs","sites":["wiki.test","graphs.test"],
      "tabs":[{"title":"Onboarding handbook","site":"wiki.test"},{"title":"","site":"wiki.test"}],
      "tabsOmitted":4}
    """#)
  #expect(tabs.title == "See your open tabs?")
  #expect(tabs.subject == .command("Onboarding handbook (wiki.test)\nwiki.test\ngraphs.test\nAnd 4 more"))
  let picture = try answered(
    "browser_screenshot",
    #"""
    "browser":{"tool":"browser_screenshot","site":"wiki.test","tab":"web:1",
      "tabs":[{"title":"Onboarding handbook","site":"wiki.test"}]}
    """#)
  #expect(picture.title == "Take a picture of wiki.test?")
  #expect(picture.detail == "Onboarding handbook")
  #expect(picture.subject == .none)
  let act = try answered(
    "browser_act",
    #"""
    "browser":{"tool":"browser_act","site":"expenses.test","tab":"web:2","steps":[
      {"kind":"type","element":3,"text":"Lisbon","omitted":0},{"kind":"click","element":9},
      {"kind":"scroll","deltaY":-200}]}
    """#)
  #expect(act.subject == .command("Type “Lisbon” in item 3\nClick item 9\nScroll up"))
}

@Test func aPlanStepsWordThePhoneDoesNotKnowKeepsTheChatOpen() throws {
  let words = ["pending", "in_progress", "done", "failed", "skipped", "paused"]
  let steps = words.map { #"{"text":"A step","status":"\#($0)"}"# }.joined(separator: ",")
  let plan = try JSONDecoder().decode(
    NessaPlan.self,
    from: Data(#"{"version":"v","turnId":"t","steps":[\#(steps)],"running":true}"#.utf8))
  #expect(plan.steps.map(\.status) == [.pending, .running, .done, .failed, .skipped, .pending])
}

private func question(_ asks: NessaQuestion.Ask...) -> QuestionAnswer {
  QuestionAnswer(
    NessaQuestion(question: "q", executionId: "t", questionId: "1", message: "", asks: asks))
}
private let options = [
  NessaQuestion.Option(value: "a", label: "A"), NessaQuestion.Option(value: "b", label: "B"),
]

@Test func oneChoiceReplacesTheOtherAndOwnWordsReplaceBoth() {
  let ask = NessaQuestion.Ask(key: "k", prompt: "Which?", options: options)
  var answer = question(ask)
  #expect(!answer.canSend)
  answer.toggle("a", of: ask)
  answer.toggle("b", of: ask)
  #expect(answer.choices == [NessaQuestionChoice(key: "k", values: ["b"])])
  answer.say(" Neither ", for: ask)
  #expect(answer.choices == [NessaQuestionChoice(key: "k", values: [], ownWords: "Neither")])
  answer.toggle("a", of: ask)
  #expect(answer.choices == [NessaQuestionChoice(key: "k", values: ["a"])])
  answer.toggle("nowhere", of: ask)
  #expect(answer.choices[0].values == ["a"])
}

@Test func aNeededChoiceIsNotReplacedByWordsAndSkippedAsksAreNotSent() {
  let needed = NessaQuestion.Ask(
    key: "n", prompt: "Which?", multiSelect: true, required: true, options: options)
  let spare = NessaQuestion.Ask(key: "s", prompt: "And?", freeText: false, options: options)
  var answer = question(needed, spare)
  answer.say("Because", for: needed)
  #expect(!answer.canSend)
  answer.toggle("b", of: needed)
  answer.toggle("a", of: needed)
  answer.say("no", for: spare)
  #expect(answer.canSend)
  #expect(
    answer.choices == [NessaQuestionChoice(key: "n", values: ["a", "b"], ownWords: "Because")])
}

@Test func theLineInTheChatIsAboutWhatIsBehindIt() {
  func summary(_ statuses: [String]) -> String? {
    let tools = statuses.enumerated().map {
      tool("\($0.offset)", "execute", "Step \($0.offset)", status: $0.element)
    }
    let parts = tools.enumerated().map { called($0.offset, $0.element.toolId) }
    return turn(parts, tools, status: "running").runs[0].summary
  }
  #expect(summary(["running"]) == nil)
  #expect(summary(["completed", "running"]) == "Step 0")
  #expect(summary(["completed", "completed", "running"]) == "Ran 2 tools")
}

@Test func aDurationReadsAsAPersonSaysIt() {
  #expect([0.2, 9, 59.6, 125, 3_780].map { ChatStep.words(for: $0) } == ["1s", "9s", "1m 0s", "2m 5s", "1h 3m"])
}

@Test func outputTellsChecksThatHeldFromThoseThatDidNot() {
  let tests = StepOutput("✓ shares the width\n✗ keeps four panes\n  expected 4, received 5")
  #expect(tests.lines.map(\.tone) == [.passed, .failed, .quiet])
  #expect(StepOutput("one\ntwo").lines.map(\.tone) == [.plain, .plain])
}

@Test func longOutputKeepsItsEndAndSaysWhatCameBefore() {
  let output = StepOutput((1...250).map(String.init).joined(separator: "\n"))
  #expect(output.earlier == 50)
  #expect(output.lines.first?.text == "51" && output.lines.last?.text == "250")
}
