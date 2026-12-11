import Testing

@testable import MoonRabbit

struct ProgramAttentionTests {
    @Test
    func acknowledgingStatusPreservesTitleAttention() {
        let status = ProgramStatus(
            id: "", state: .working, isAcknowledged: false, app: "codex"
        )
        .consideringCodexTitle(requiresAction: true)
        let acknowledged = status.acknowledged
        #expect(acknowledged.isAcknowledged && acknowledged.needsInput)
        #expect(acknowledged.id == status.id && acknowledged.state == status.state)
        #expect(acknowledged.app == status.app)
    }

    @Test
    func displaysTheLatestBlockedQuestionWithReadableText() {
        let first = ProgramStatus(
            id: "first", state: .blocked, isAcknowledged: false, question: "First?")
        let latest = ProgramStatus(
            id: "second", state: .blocked, isAcknowledged: false,
            question: "  Caffè \u{202e}or tea?  ")
        let blank = ProgramStatus(
            id: "blank", state: .blocked, isAcknowledged: false, question: " \u{202e}")
        let working = ProgramStatus(
            id: "", state: .working, isAcknowledged: false, question: "Old?")
        #expect(ProgramAttention.question(for: [first, latest, blank, working]) == "Caffè or tea?")
        #expect(ProgramAttention.question(for: [blank, working]) == nil)
    }

    @Test(arguments: [
        "\u{2060}", " \u{034f}\u{00ad} ", "\u{200d}\u{fe0f}",
        "\u{2800}", "\u{2800}\u{fe0f} \u{fffa}", "\u{fff9}\u{fffa}\u{fffb}",
    ])
    func anInvisibleQuestionDoesNotConcealAReadableQuestion(invisible: String) {
        let readable = ProgramStatus(
            id: "first", state: .blocked, isAcknowledged: false, question: "Which branch?")
        let blank = ProgramStatus(
            id: "second", state: .blocked, isAcknowledged: false, question: invisible)
        #expect(ProgramAttention.question(for: [readable, blank]) == readable.question)
        #expect(ProgramAttention.question(for: [blank]) == nil)
    }

    @Test
    func normalizesQuestionSeparatorsAndKeepsVisibleGraphemes() {
        let emoji = "\u{1f469}\u{200d}\u{1f4bb}\u{fe0f}"
        let question = ProgramStatus(
            id: "first", state: .blocked, isAcknowledged: false,
            question: "Deploy?\u{2028}\u{2029}Review\u{2060} with \(emoji)")
        #expect(ProgramAttention.question(for: [question]) == "Deploy? Review with \(emoji)")
    }

    @Test
    func keepsBrailleSpacingAndDropsInterlinearAnnotationControls() {
        let question = ProgramStatus(
            id: "prompt", state: .blocked, isAcknowledged: false,
            question: "\u{fff9}\u{281f}\u{fffa}\u{2800}\u{281d}\u{fffb}?")
        #expect(ProgramAttention.question(for: [question]) == "\u{281f}\u{2800}\u{281d}?")
    }

    @Test
    func recognizesExplicitBlocksAtAnyRecordDepth() {
        let blocked = ProgramStatus(id: "question", state: .blocked, isAcknowledged: false)
        let root = ProgramStatus(id: "", state: .blocked, isAcknowledged: false)
        let working = ProgramStatus(id: "", state: .idle, isAcknowledged: false)
        #expect(!ProgramAttention.needsInput(for: []))
        #expect(!ProgramAttention.needsInput(for: [working]))
        #expect(ProgramAttention.needsInput(for: [root]))
        #expect(ProgramAttention.needsInput(for: [working, blocked]))
        #expect(ProgramAttention.needsInput(for: [blocked, working]))
    }

    @Test(arguments: [
        ("[ ! ] Action Required", true),
        ("[ . ] Action Required | Moon Rabbit", true),
        ("● [ ! ] Action Required | Moon Rabbit", true),
        ("[ ! ] Action Required work notes", false),
        ("Notes | [ ! ] Action Required", false),
        ("", false),
    ])
    func matchesCodexActionTitle(title: String, requiresAction: Bool) {
        #expect(ProgramAttention.codexTitleRequiresAction(title) == requiresAction)
    }

    @Test(arguments: [
        ("", "codex", ProgramStatus.State.working, true),
        ("", "codex", .idle, false),
        ("", "codex", .done, false),
        ("prompt", "codex", .working, false),
        ("", "another-program", .working, false),
    ])
    func onlyAWorkingCodexRootCanInheritAttention(
        id: String, app: String, state: ProgramStatus.State, canUseTitle: Bool
    ) {
        let report = ProgramStatus(id: id, state: state, isAcknowledged: false, app: app)
        #expect(report.consideringCodexTitle(requiresAction: true).needsInput == canUseTitle)
        #expect(!report.consideringCodexTitle(requiresAction: false).needsInput)
    }

    @Test
    func showsOnlyAnUnacknowledgedRootResult() {
        #expect(ProgramStatus(id: "", state: .done, isAcknowledged: false).hasReadyResult)
        #expect(!ProgramStatus(id: "worker", state: .done, isAcknowledged: false).hasReadyResult)
        #expect(!ProgramStatus(id: "", state: .idle, isAcknowledged: false).hasReadyResult)
        #expect(!ProgramStatus(id: "", state: .done, isAcknowledged: true).hasReadyResult)
    }

    @Test
    func jumpsForwardThenWrapsInTabOrder() {
        let tabs = [true, false, true, false, true]
        #expect(ProgramAttention.nextTab(after: 0, in: tabs) == 2)
        #expect(ProgramAttention.nextTab(after: 2, in: tabs) == 4)
        #expect(ProgramAttention.nextTab(after: 4, in: tabs) == 0)
    }

    @Test
    func startsAtTheFirstMatchWithoutACurrentTab() {
        let tabs = [false, true, true]
        #expect(ProgramAttention.nextTab(after: nil, in: tabs) == 1)
        #expect(ProgramAttention.nextTab(after: -1, in: tabs) == 1)
        #expect(ProgramAttention.nextTab(after: tabs.count, in: tabs) == 1)
    }

    @Test
    func staysPutWhenThereIsNoOtherMatch() {
        #expect(ProgramAttention.nextTab(after: nil, in: []) == nil)
        #expect(ProgramAttention.nextTab(after: 1, in: [false, true, false]) == nil)
        #expect(ProgramAttention.nextTab(after: 0, in: [false, false]) == nil)
    }
}

struct ProgramAttentionStateTests {
    @Test
    func inputAcknowledgesOnlyTheCurrentRootResult() throws {
        let child = ProgramStatus(id: "worker", state: .working, isAcknowledged: false)
        let beforeResult = ProgramAttentionState().receivingStatus(child)
        #expect(beforeResult.acknowledgingResult() == nil)

        let ready = beforeResult.receivingStatus(codexStatus(.done))
        let acknowledged = try #require(ready.acknowledgingResult())
        #expect(acknowledged.acknowledgingResult() == nil)
        let settled = acknowledged.clearingActiveStatuses()
        #expect(settled.statuses.first?.hasReadyResult == false)

        let replacement = settled.receivingStatus(codexStatus(.done))
        #expect(replacement.statuses.first?.hasReadyResult == true)
    }

    @Test(arguments: [true, false])
    func appliesActionTitleInEitherReceiptOrder(titleFirst: Bool) {
        let initial = ProgramAttentionState()
        let working = codexStatus(.working)
        let attention =
            titleFirst
            ? initial.receivingTitle(requiresAction: true).receivingStatus(working)
            : initial.receivingStatus(working).receivingTitle(requiresAction: true)
        #expect(attention.statuses.first?.needsInput == true)
        #expect(attention.receivingTitle(requiresAction: false).statuses.first?.needsInput == false)
    }

    @Test(arguments: [ProgramStatus.State.done, .idle])
    func firstInactiveRootSupersedesPendingTitle(state: ProgramStatus.State) {
        let attention = ProgramAttentionState().receivingTitle(requiresAction: true)
        let ended = attention.receivingStatus(codexStatus(state))
        let next = ended.receivingStatus(codexStatus(.working))
        #expect(next.statuses.first?.needsInput == false)
    }

    @Test
    func childUpdatePreservesATitleForTheNextRoot() {
        let child = ProgramStatus(id: "child", state: .working, isAcknowledged: false, app: "codex")
        let attention = ProgramAttentionState().receivingStatus(codexStatus(.done))
            .receivingTitle(requiresAction: true)
            .receivingStatus(child)
            .receivingStatus(codexStatus(.working))
        #expect(attention.statuses.first?.needsInput == false)
        #expect(attention.statuses.last?.needsInput == true)
    }

    @Test
    func clearingAnEmptyStoreClearsPendingAttention() {
        let attention = ProgramAttentionState()
            .receivingTitle(requiresAction: true)
            .clearingStatus(id: "")
            .receivingStatus(codexStatus(.working))
        #expect(attention.statuses.first?.needsInput == false)
    }

    @Test
    func reportLimitUsesUpdateOrderAndClearingRemovesOnlyTheRequestedSubtree() {
        let branch = ProgramStatus(id: "job10/worker", state: .blocked, isAcknowledged: false)
        let statuses = (0..<256).map {
            ProgramStatus(id: "job\($0)", state: .working, isAcknowledged: false)
        }
        let full = statuses.reduce(ProgramAttentionState().receivingStatus(branch)) {
            state, status in
            state.receivingStatus(status)
        }
        #expect(full.statuses.count == 256)
        #expect(full.statuses.first?.id == "job0")

        let updated = full.receivingStatus(statuses[10]).receivingStatus(branch)
        #expect(updated.statuses.first?.id == "job1")
        #expect(updated.statuses.suffix(2).map(\.id) == ["job10", "job10/worker"])
        let cleared = updated.clearingStatus(id: "job10")
        #expect(cleared.statuses.count == 254)
        #expect(cleared.statuses.contains { $0.id == "job100" })
        #expect(cleared.clearingStatus(id: "job10") == cleared)
    }

    func codexStatus(_ state: ProgramStatus.State) -> ProgramStatus {
        ProgramStatus(id: "", state: state, isAcknowledged: false, app: "codex")
    }
}
