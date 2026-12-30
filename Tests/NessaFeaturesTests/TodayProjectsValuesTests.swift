import NessaDesignSystem
import Testing

@testable import NessaFeatures

struct TodayProjectsValuesTests {
  private let gateway = GatewayID.standIn("test")

  private func makeWorkingChats(count: Int) -> [TodayChatRowValue] {
    (0..<count).map { index in
      TodayChatRowValue(
        id: GatewayItemID(gateway: gateway, raw: "work-\(index)"),
        title: "Worker \(index)",
        detail: "Running checks",
        age: "\(index + 1)m",
        agent: index % 2 == 0 ? "claude" : "codex",
        state: .working(done: index % 3 == 0 ? 2 : nil, total: index % 3 == 0 ? 5 : nil)
      )
    }
  }

  @Test func todayOmitsQuestionsSectionWhenEmpty() {
    let empty = TodayValues(questions: [], working: [])
    #expect(!empty.showsQuestionsSection)
    #expect(empty.isEmpty)

    let workingOnly = TodayValues(questions: [], working: makeWorkingChats(count: 1))
    #expect(!workingOnly.showsQuestionsSection)
    #expect(!workingOnly.isEmpty)

    let question = TodayQuestionValue(
      id: GatewayItemID(gateway: gateway, raw: "q-1"),
      title: "Approve?",
      prompt: "Run migration",
      sourceLabel: "nessa-ios",
      agent: "claude",
      options: [TodayQuestionOptionValue(id: "yes", title: "Approve", isRecommended: true)]
    )
    let withQuestion = TodayValues(questions: [question], working: [])
    #expect(withQuestion.showsQuestionsSection)
    #expect(!withQuestion.isEmpty)
  }

  private func waiting(_ permission: NessaPermission?) -> TodayQuestionValue {
    TodayQuestionValue(
      GatewaysViewModel.MergedDecision(
        id: GatewayItemID(gateway: gateway, raw: "c1"), permission: permission,
        source: DecisionSource(
          chatName: "Fix sync", agentName: "Claude", projectName: "nessa-ios", updatedAtMs: 1,
          preview: "Shall I go on?"),
        computerLabel: "Studio"),
      agent: "claude")
  }

  private func permission(
    _ review: String, tool: String = "Bash", arguments: String = #"{"command":"rm -rf build"}"#
  ) -> NessaPermission {
    NessaPermission(
      review: review, executionId: "t1", permissionId: review, title: "Run a command",
      toolName: tool, argumentsJson: arguments,
      options: [.init(id: "allow", label: "Allow", effect: "allow")])
  }

  @Test func aQuestionTheAgentAsksInItsChatIsAnsweredThere() {
    let asked = waiting(nil)
    #expect(asked.review == nil)
    #expect(asked.options.isEmpty)
    #expect(asked.title == "Fix sync")
    #expect(asked.prompt == "Shall I go on?")
    #expect(asked.sourceLabel == "nessa-ios · Studio")
  }

  @Test func anApprovalOnTodayCarriesWhatItWouldLetTheAgentDo() {
    let asked = waiting(permission("r1"))
    #expect(asked.review == "r1")
    #expect(asked.request != nil)
    #expect(asked.options.map(\.id) == ["allow"])
    #expect(asked.options.allSatisfy { !$0.isRecommended })
    // The next review in the same chat is another question.
    #expect(asked.id == waiting(permission("r2")).id)
    #expect(asked.key != waiting(permission("r2")).key)
  }

  @Test func whatAnAgentWouldGetIsSaidBesideItsQuestion() {
    let asked = waiting(
      permission(
        "r1", tool: "ask_owner",
        arguments: #"{"question":"Go on alone?","choices":[{"label":"Yes"},{"label":"No"}],"access":{"mode":"full","grants":["Runs any command"]}}"#))
    #expect(asked.title == "Go on alone?")
    #expect(asked.grants == ["Runs any command"])
  }

  @Test func aRowSaysWhatMattersMost() {
    #expect(TodayChatState.of(asks: true, working: true, unread: true) == .asks)
    #expect(
      TodayChatState.of(asks: false, working: true, unread: true)
        == .working(done: nil, total: nil))
    #expect(TodayChatState.of(asks: false, working: false, unread: true) == .done)
    #expect(TodayChatState.of(asks: false, working: false, unread: false) == .quiet)
  }

  @Test func aProjectCountsWaitingAgentsApartFromWorkingOnes() {
    let working = makeWorkingChats(count: 2)
    let asking = TodayChatRowValue(
      id: GatewayItemID(gateway: gateway, raw: "asks"), title: "Signing", detail: "", age: "now",
      agent: nil, state: .asks, isSelected: false)
    #expect(ProjectRowValue.summary(of: working) == "2 working")
    #expect(ProjectRowValue.summary(of: working + [asking]) == "2 working, 1 question")
    #expect(ProjectRowValue.summary(of: [asking, asking]) == "2 questions")

    // The project's own page says the same, its coordinator's question included.
    let coordinator = TodayChatRowValue(
      id: GatewayItemID(gateway: gateway, raw: "lead"), title: "Coordinator", detail: "",
      age: "now", agent: nil, state: .asks, isSelected: false)
    let page = ProjectValues(
      name: "home",
      groups: .build(coordinator: coordinator, chats: working + [asking, coordinator]))
    #expect(page.detail == ProjectRowValue.summary(of: working + [asking, coordinator]))
    #expect(ProjectValues(name: "home").detail == nil)
  }

  @Test func projectStackHandlesZeroOneAndTwentyWorkingAgents() {
    let projectID = GatewayItemID(gateway: gateway, raw: "proj-1")

    let zero = ProjectRowValue(id: projectID, name: "nessa-ios", detail: "Quiet", workingAgents: [])
    #expect(zero.avatarStackItems.isEmpty)
    #expect(zero.overflowCount == 0)
    #expect(zero.overflowLabel == nil)
    #expect(zero.previewAgents.isEmpty)
    #expect(!zero.showsAllLink)

    let one = ProjectRowValue(
      id: projectID,
      name: "nessa-ios",
      detail: "1 working",
      workingAgents: makeWorkingChats(count: 1)
    )
    #expect(one.avatarStackItems.count == 1)
    #expect(one.overflowCount == 0)
    #expect(one.overflowLabel == nil)
    #expect(one.previewAgents.count == 1)
    #expect(!one.showsAllLink)

    let twenty = ProjectRowValue(
      id: projectID,
      name: "nessa-ios",
      detail: "20 working",
      workingAgents: makeWorkingChats(count: 20)
    )
    #expect(twenty.avatarStackItems.count == 20)
    #expect(twenty.overflowCount == 17)
    #expect(twenty.overflowLabel == "+17")
    #expect(twenty.previewAgents.count == 5)
    #expect(twenty.showsAllLink)
    #expect(twenty.showAllLabel == "Show all 20")
  }

  @Test func chatStateMapsProgressRingAndBadges() {
    #expect(TodayChatState.working(done: 2, total: 4).progressMode == .determinate(0.5))
    #expect(TodayChatState.working(done: nil, total: nil).progressMode == .indeterminate)
    #expect(TodayChatState.working(done: 0, total: 0).progressMode == .indeterminate)
    #expect(TodayChatState.working(done: 1, total: 3).badge == nil)

    #expect(TodayChatState.asks.progressMode == nil)
    #expect(TodayChatState.asks.badge == .asks)

    #expect(TodayChatState.done.progressMode == nil)
    #expect(TodayChatState.done.badge == .done)

    #expect(TodayChatState.quiet.progressMode == nil)
    #expect(TodayChatState.quiet.badge == nil)
  }

  @Test func projectChatGroupsPartitionNeedsYouWorkingAndEarlier() {
    let coordinator = TodayChatRowValue(
      id: GatewayItemID(gateway: gateway, raw: "coord"),
      title: "Coordinator",
      detail: "Leading",
      age: "now",
      agent: "claude",
      state: .working(done: nil, total: nil)
    )
    let asks = TodayChatRowValue(
      id: GatewayItemID(gateway: gateway, raw: "asks"),
      title: "Waiting",
      detail: "Question",
      age: "1m",
      agent: "codex",
      state: .asks
    )
    let working = TodayChatRowValue(
      id: GatewayItemID(gateway: gateway, raw: "work"),
      title: "Active",
      detail: "Building",
      age: "2m",
      agent: "claude",
      state: .working(done: 1, total: 4)
    )
    let done = TodayChatRowValue(
      id: GatewayItemID(gateway: gateway, raw: "done"),
      title: "Finished",
      detail: "Passed",
      age: "1h",
      agent: "gemini",
      state: .done
    )
    let quiet = TodayChatRowValue(
      id: GatewayItemID(gateway: gateway, raw: "quiet"),
      title: "Old",
      detail: "Earlier",
      age: "2d",
      agent: nil,
      state: .quiet
    )

    let groups = ProjectChatGroups.build(
      coordinator: coordinator,
      chats: [coordinator, asks, working, done, quiet]
    )

    #expect(groups.coordinator?.id == coordinator.id)
    #expect(groups.needsYou.map(\.id) == [asks.id])
    #expect(groups.working.map(\.id) == [working.id])
    #expect(groups.earlier.map(\.id) == [done.id, quiet.id])
  }

  @Test func searchFilterMatchesAcrossTitlePreviewProjectComputerAndAgent() {
    let items = [
      SearchChatItem(
        id: GatewayItemID(gateway: gateway, raw: "1"),
        title: "Refactor tokens",
        preview: "Updated Colors.swift",
        projectName: "nessa-ios",
        computerLabel: "Studio Mac",
        age: "2m",
        agent: "claude",
        state: .working(done: nil, total: nil)
      ),
      SearchChatItem(
        id: GatewayItemID(gateway: gateway, raw: "2"),
        title: "Server sync",
        preview: "Fixed timeout",
        projectName: "nessa-agent",
        computerLabel: "Mini",
        age: "1h",
        agent: "codex",
        state: .done
      ),
    ]

    #expect(SearchValues.filter(items, query: "").count == 2)
    #expect(SearchValues.filter(items, query: "COLORS").map(\.id.raw) == ["1"])
    #expect(SearchValues.filter(items, query: "nessa-agent").map(\.id.raw) == ["2"])
    #expect(SearchValues.filter(items, query: "studio").map(\.id.raw) == ["1"])
    #expect(SearchValues.filter(items, query: "codex").map(\.id.raw) == ["2"])
    #expect(SearchValues.filter(items, query: "missing").isEmpty)
  }

  @Test func formatAgeProducesCompactBuckets() {
    let now = 10_000_000_000.0
    #expect(TodayValues.formatAge(updatedAtMs: now - 30_000, nowMs: now) == "now")
    #expect(TodayValues.formatAge(updatedAtMs: now - 3 * 60_000, nowMs: now) == "3m")
    #expect(TodayValues.formatAge(updatedAtMs: now - 2 * 3_600_000, nowMs: now) == "2h")
    #expect(TodayValues.formatAge(updatedAtMs: now - 4 * 86_400_000, nowMs: now) == "4d")
  }
}
