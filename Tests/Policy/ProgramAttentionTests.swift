import Testing

@testable import MoonRabbit

struct ProgramAttentionTests {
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
        let titled = report.consideringCodexTitle(requiresAction: true)
        #expect(titled.needsInput == canUseTitle)
        let acknowledged = titled.acknowledged
        #expect(acknowledged.isAcknowledged && acknowledged.needsInput == canUseTitle)
        #expect(acknowledged.id == id && acknowledged.state == state && acknowledged.app == app)
        #expect(!report.consideringCodexTitle(requiresAction: false).needsInput)
    }

    @Test
    func showsOnlyAnUnacknowledgedRootResult() {
        #expect(ProgramStatus(id: "", state: .done, isAcknowledged: false).hasReadyResult)
        #expect(!ProgramStatus(id: "worker", state: .done, isAcknowledged: false).hasReadyResult)
        #expect(!ProgramStatus(id: "", state: .idle, isAcknowledged: false).hasReadyResult)
        #expect(!ProgramStatus(id: "", state: .done, isAcknowledged: true).hasReadyResult)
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
    func clearingTheRootOrAllActiveWorkDiscardsThePendingTitle() {
        let empty = ProgramAttentionState()
        let child = ProgramStatus(id: "child", state: .blocked, isAcknowledged: false)
        let full = empty.receivingStatus(codexStatus(.working)).receivingStatus(child)
        for state in [empty, full] {
            let pending = state.receivingTitle(requiresAction: true)
            for cleared in [pending.clearingStatus(id: ""), pending.clearingActiveStatuses()] {
                #expect(cleared.statuses.isEmpty)
                let next = cleared.receivingStatus(codexStatus(.working))
                #expect(next.statuses == [codexStatus(.working)])
            }
        }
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
