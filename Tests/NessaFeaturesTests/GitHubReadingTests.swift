import Foundation
import Testing

@testable import NessaFeatures

private let item = GitHubItem(repository: GitHubRepository("o/r")!, number: 7)
private func pull(
  _ state: GitHubPull.State = .open, checks: GitHubCheck.State = .pass,
  runs: [GitHubCheck.State] = [.pass], review: GitHubPull.Review = .approved,
  conflicts: Bool = false
) -> GitHubPull {
  GitHubPull(
    item: item, title: "T", state: state, review: review, checks: checks,
    checkRuns: runs.enumerated().map { GitHubCheck(name: "\($0.offset)", state: $0.element) },
    author: "a", branch: "b", conflicts: conflicts, updatedAtMs: 0)
}
private func detail(
  _ pull: GitHubPull = pull(), _ mergeable: GitHubPullDetail.Mergeable = .ready,
  methods: [GitHubPullDetail.MergeMethod] = [.squash], head: String = "h1",
  reviews: [GitHubReview] = []
) -> GitHubPullDetail {
  GitHubPullDetail(
    pull: pull, head: head, body: "", reviews: reviews, mergeable: mergeable, methods: methods)
}
private func review(
  _ id: Int, _ author: String, _ verdict: GitHubReview.Verdict, _ body: String = "", notes: Int = 0,
  notesWhole: Bool = true
) -> GitHubReview {
  GitHubReview(
    id: "\(id)", author: author, verdict: verdict, body: body, notes: notes,
    notesWhole: notesWhole, submittedAtMs: Double(id))
}

@Test func aPullRequestSaysWhatStandsInItsWay() {
  #expect(pull().standing.text == "All checks passed")
  #expect(pull(checks: .fail, runs: [.fail, .pass, .fail]).standing.text == "2 of 3 checks failed")
  #expect(pull(checks: .pending).standing.text == "Checks running")
  let partly = GitHubPull(
    item: item, title: "", checks: .pending, checkRuns: [GitHubCheck(name: "a", state: .pass)],
    checksWhole: false, author: "", branch: "", updatedAtMs: 0)
  #expect(partly.standing.text == "Some checks couldn’t be read")
  #expect(pull(runs: []).standing.text == "No checks")
  #expect(pull(conflicts: true).standing.text == "Conflicts with main")
  #expect(pull(.draft).standing.text == "Draft, all checks passed")
  #expect(pull(.merged, conflicts: true).standing.text == "Merged")
}

@Test func onlyWhatGitHubAllowsCanBeMerged() {
  #expect(detail().mergeState == .ready)
  #expect(detail(pull(), .checking).mergeState == .checking)
  #expect(detail(methods: []).mergeState != .ready)
  #expect(detail(pull(.draft)).mergeState == .blocked("Still a draft"))
  #expect(detail(pull(.merged)).mergeState == .merged)
  #expect(detail(pull(.closed)).mergeState == .closed)
  #expect(detail(pull(), .conflicts).mergeState == .blocked("Conflicts with main"))
  #expect(
    detail(pull(review: .required), .blocked).mergeState == .blocked("Needs an approving review"))
}

@Test func oneReviewerIsOneRowWithTheirLastWord() {
  let rows = GitHubReviewer.all(in: [
    review(1, "mira", .changes, "Fix it"), review(2, "codex[bot]", .commented, notes: 1),
    review(3, "mira", .approved), review(4, "mira", .commented, "Thanks", notes: 2),
    review(5, "jo", .changes),
  ])
  #expect(rows.map(\.author) == ["jo", "mira", "codex[bot]"])
  #expect(rows.map(\.line) == ["jo asked for changes", "mira approved", "Codex left 1 note"])
  #expect(rows[1].body == "Thanks")
  let partly = GitHubReviewer.all(in: [
    review(1, "jo", .commented, notes: 3, notesWhole: false), review(2, "mira", .commented),
  ])
  #expect(partly.map(\.line) == ["mira commented", "jo left notes"])
}

@Test func whatGitHubHidesIsHiddenAndCodeStaysAsItIs() {
  let text = GitHubText.readable(
    "<!-- made\nby --> Hi<br/>\n\n\n\n<details><summary>More</summary>\n\nx < y\n\n```html\n<!-- kept --><p>\n```\n</details>")
  #expect(text == "Hi\n\nMore\n\nx < y\n\n```html\n<!-- kept --><p>\n```")
  #expect(GitHubText.readable("<!-- only -->").isEmpty)
  #expect(GitHubText.readable("a `<div>` b\n~~~\n```\n<p>\n~~~\n<p>c") .hasSuffix("```\n<p>\n~~~\nc"))
}

@Test func durationsAndNamesReadShort() {
  #expect([58, 60, 130, 3_600, 3_840].map(GitHubText.duration) == ["58s", "1m", "2m 10s", "1h", "1h 4m"])
  #expect(GitHubText.person("chatgpt-codex-connector[bot]") == "Codex")
  #expect(GitHubText.person("mira") == "mira")
}

/// Answers from what it is given, and counts what it is asked.
private actor FakeGitHub: GitHubGateway {
  var details: [GitHubPullDetail]
  var pages: [WorkPage<GitHubPullFile>] = []
  var refusal: WorkRefusal?
  var said: [GitHubComment] = []
  /// The commit each read of the files tells, in order; none once they run out.
  var heads: [String] = []
  func tell(_ heads: [String]) { self.heads = heads }
  private(set) var merges: [String] = []
  private(set) var fileReads = 0
  init(_ details: [GitHubPullDetail], pages: [WorkPage<GitHubPullFile>] = []) {
    self.details = details
    self.pages = pages
  }
  /// Runs while a comment or a new issue is on its way.
  private var meanwhile: (@MainActor @Sendable () -> Void)?
  func meanwhile(_ run: @escaping @MainActor @Sendable () -> Void) { meanwhile = run }
  func refuse(_ code: String?) { refusal = code.map { WorkRefusal(code: $0) } }
  func feed(of repository: GitHubRepository) -> GitHubFeed { GitHubFeed(issues: [], pulls: []) }
  func pull(_ item: GitHubItem) -> GitHubPullDetail {
    details.count > 1 ? details.removeFirst() : details[0]
  }
  func files(of item: GitHubItem, after: String?) throws
    -> (part: WorkPage<GitHubPullFile>, head: String?)
  {
    fileReads += 1
    if after != nil, let refusal { throw refusal }
    return (pages[after.flatMap { Int($0) } ?? 0], heads.isEmpty ? nil : heads.removeFirst())
  }
  func description(of item: GitHubItem) -> (text: String, cut: Bool) { ("", false) }
  func comments(on item: GitHubItem) -> (items: [GitHubComment], cut: Bool) { (said, false) }
  func comment(_ body: String, on item: GitHubItem) async throws -> GitHubComment {
    await meanwhile?()
    let made = GitHubComment(id: said.count + 1, author: "me", body: body, createdAtMs: 0)
    if let refusal {
      if refusal.code == "lost" { said.append(made) }
      throw refusal
    }
    said.append(made)
    return made
  }
  func openIssue(_ title: String, body: String, in repository: GitHubRepository) async throws
    -> GitHubIssue
  {
    await meanwhile?()
    if let refusal { throw refusal }
    return GitHubIssue(item: item, title: title, author: "me", updatedAtMs: 0)
  }
  func merge(_ item: GitHubItem, head: String, by method: GitHubPullDetail.MergeMethod) throws {
    if let refusal { throw refusal }
    merges.append("\(head) \(method.rawValue)")
  }
}

@Test func aRepositoryIsAnOwnerAndAName() throws {
  #expect(GitHubRepository("nessalabs/nessa-ios")?.shortName == "nessa-ios")
  for name in ["", "project-1", "/r", "o/", "o/r/x"] { #expect(GitHubRepository(name) == nil) }
  let data = Data(#"["o/r"]"#.utf8)
  let read = try JSONDecoder().decode([GitHubRepository].self, from: data)
  #expect(try JSONEncoder().encode(read.map(\.name)) == JSONEncoder().encode(read))
  #expect(throws: DecodingError.self) {
    try JSONDecoder().decode([GitHubRepository].self, from: Data(#"["project-1"]"#.utf8))
  }
}

@MainActor private func model(_ port: FakeGitHub, _ reads: GitHubReads = GitHubReads()) -> PullModel {
  PullModel(port: port, key: GitHubReads.Key(gateway: GatewayID(rawValue: "mac")!, item: item), reads: reads)
}
private func file(_ path: String) -> GitHubPullFile {
  GitHubPullFile(path: path, status: .modified, additions: 1, deletions: 0, patch: nil)
}

@MainActor @Test func mergingNamesTheCommitThatWasRead() async {
  let port = FakeGitHub([detail(head: "h1"), detail(head: "h2")])
  let model = model(port)
  await model.merge(by: .squash)
  #expect(await port.merges.isEmpty, "nothing was read yet")
  await model.load()
  await model.merge(by: .squash)
  #expect(await port.merges == ["h1 squash"])
  #expect(model.detail.value?.mergeState == .merged)
  await model.merge(by: .squash)
  #expect(await port.merges.count == 1)
}

@MainActor @Test func aBranchThatMovedIsReadAgainAndNotMerged() async {
  let port = FakeGitHub([detail(head: "h1"), detail(head: "h2")])
  let model = model(port)
  await model.load()
  await port.refuse("github_head_moved")
  await model.merge(by: .merge)
  #expect(model.detail.value?.head == "h2")
  #expect(model.mergeFailure == GitHubCopy.reason(WorkRefusal(code: "github_head_moved")))
}

@MainActor @Test func aMergeWhoseAnswerWasLostIsNotCalledFailed() async {
  let port = FakeGitHub([detail(), detail(pull(.merged))])
  let model = model(port)
  await model.load()
  await port.refuse("lost")
  await model.merge(by: .merge)
  #expect(model.mergeFailure == nil)
  #expect(model.detail.value?.mergeState == .merged)
}

@MainActor @Test func filesAreReadInPartsOnceForACommit() async {
  let port = FakeGitHub(
    [detail(head: "h1"), detail(head: "h1"), detail(head: "h2")],
    pages: [WorkPage(items: [file("a")], next: "1"), WorkPage(items: [file("b")])])
  let reads = GitHubReads()
  let model = model(port, reads)
  await model.loadFiles()
  #expect(model.files.value?.map(\.path) == ["a", "b"] && model.filesWhole)
  await model.loadFiles()
  #expect(await port.fileReads == 2, "the same commit has the same files")
  await model.loadFiles()
  #expect(await port.fileReads == 4, "a newer commit has files of its own")
  #expect(reads.pulls[model.key]?.files?.head == "h2")
}

@MainActor @Test func filesOfANewerCommitStartThePullRequestAgain() async {
  let port = FakeGitHub(
    [detail(head: "h1"), detail(head: "h2")],
    pages: [WorkPage(items: [file("a")], next: "1"), WorkPage(items: [file("b")])])
  let reads = GitHubReads()
  let model = model(port, reads)
  await port.tell(["h1", "h2", "h2", "h2"])
  await model.loadFiles()
  #expect(model.detail.value?.head == "h2")
  #expect(model.files.value?.map(\.path) == ["a", "b"] && model.filesWhole)
  #expect(reads.pulls[model.key]?.files?.head == "h2")
}

@MainActor @Test func aBranchThatKeepsMovingStopsTheReadingAndSaysSo() async {
  let port = FakeGitHub([detail(head: "h1")], pages: [WorkPage(items: [file("a")])])
  let model = model(port)
  await port.tell(["h2", "h3", "h4", "h5"])
  await model.loadFiles()
  #expect(await port.fileReads == 3)
  #expect(!model.filesWhole)
  #expect(model.filesFailure == GitHubCopy.reason(WorkRefusal(code: "github_head_moved")))
}

@MainActor @Test func aLaterPartThatFailsKeepsTheFilesAndGoesOnFromThere() async {
  let port = FakeGitHub(
    [detail(head: "h1")],
    pages: [WorkPage(items: [file("a")], next: "1"), WorkPage(items: [file("b")])])
  let model = model(port)
  await port.refuse("github_unreachable")
  await model.loadFiles()
  #expect(model.files.value?.map(\.path) == ["a"] && !model.filesWhole)
  #expect(model.restFailure == GitHubCopy.reason(WorkRefusal(code: "github_unreachable")))
  await port.refuse(nil)
  await model.loadFiles()
  #expect(model.files.value?.map(\.path) == ["a", "b"] && model.filesWhole)
  #expect(model.restFailure == nil)
  #expect(await port.fileReads == 3)
}

@MainActor @Test func aNewIssueIsKeptUntilGitHubHasItAndThenListed() async {
  let port = FakeGitHub([detail()])
  let reads = GitHubReads()
  let home = GitHubReads.Home(gateway: GatewayID(rawValue: "mac")!, repository: item.repository)
  let first = NewIssueModel(port: port, key: home, reads: reads)
  first.draft.text = "Why"
  #expect(!first.ready, "an issue needs a title")
  first.draft.title = " Jumps "
  await port.refuse("github_unreachable")
  #expect(await first.create() == nil)
  #expect(first.failure != nil)
  await port.refuse(nil)
  let again = NewIssueModel(port: port, key: home, reads: reads)
  #expect(again.draft == .init(title: " Jumps ", text: "Why"), "leaving the screen loses nothing")
  #expect(await again.create()?.title == "Jumps")
  #expect(again.draft == .init())
  #expect(reads.made[home]?.map(\.title) == ["Jumps"])
  reads.keep([], in: home)
  #expect(reads.made[home] == nil, "the list says what is there")
}

@MainActor @Test func anIssueOnItsWayIsTheSameOneOnEveryScreen() async {
  let port = FakeGitHub([detail()])
  let reads = GitHubReads()
  let home = GitHubReads.Home(gateway: GatewayID(rawValue: "mac")!, repository: item.repository)
  let first = NewIssueModel(port: port, key: home, reads: reads)
  let reopened = NewIssueModel(port: port, key: home, reads: reads)
  first.draft.title = "Jumps"
  await port.meanwhile { #expect(reopened.creating && !reopened.ready) }
  await port.refuse("github_unreachable")
  #expect(await first.create() == nil)
  #expect(reopened.ready && reopened.failure != nil, "it says what went wrong, and can try again")
  await port.refuse(nil)
  #expect(await reopened.create() != nil)
  #expect(first.draft == .init() && !first.creating && first.failure == nil)
}

@MainActor @Test func aCommentThatGotThroughIsNotCalledFailed() async {
  let port = FakeGitHub([detail()])
  let comments = GitHubCommentsModel(port: port, item: item)
  await comments.load()
  comments.draft = " Hi "
  await comments.send()
  #expect(comments.draft.isEmpty && comments.comments.value?.map(\.body) == ["Hi"])
  await port.refuse("lost")
  comments.draft = "There"
  await comments.send()
  #expect(comments.draft.isEmpty && comments.failure == nil)
  await port.refuse("github_unreachable")
  comments.draft = "Again"
  await comments.send()
  #expect(comments.draft == "Again" && comments.failure != nil)
}

@MainActor @Test(arguments: [nil, "lost"]) func whatIsWrittenWhileACommentIsSentStays(
  refusal: String?
) async {
  let port = FakeGitHub([detail()])
  let comments = GitHubCommentsModel(port: port, item: item)
  await comments.load()
  await port.refuse(refusal)
  for (after, left) in [("First\n\nSecond", "Second"), ("Else", "Else"), ("First", "")] {
    comments.draft = "First"
    await port.meanwhile { comments.draft = after }
    await comments.send()
    #expect(comments.draft == left && comments.failure == nil)
  }
}
