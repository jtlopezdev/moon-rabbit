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
    func cleanupRemovesOnlyTheReportOwnedByTheExitedJob() throws {
        let job = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 11)
        let working = codexStatus(.working)
        let blocked = ProgramAttentionState().receivingStatus(working, foregroundJob: job)
            .receivingTitle(requiresAction: true, foregroundJob: job)
        let revisions = try #require(blocked.jobs[job])
        let cleared = blocked.clearingStatusReports(revisions: revisions)
        #expect(
            cleared.receivingStatus(working, foregroundJob: job).statuses.first?.needsInput == false
        )

        let replacement = blocked.receivingStatus(working, foregroundJob: job)
        #expect(replacement.clearingStatusReports(revisions: revisions) == replacement)
    }

    @Test
    func clearingAnEmptyStoreClearsPendingAttention() {
        let attention = ProgramAttentionState()
            .receivingTitle(requiresAction: true)
            .clearingStatus(id: "")
            .receivingStatus(codexStatus(.working))
        #expect(attention.statuses.first?.needsInput == false)
    }

    @Test(arguments: [true, false])
    func mismatchedForegroundJobsKeepTheRootWorking(titleFirst: Bool) {
        let initial = ProgramAttentionState()
        let titleJob = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 11)
        let reportJob = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 12)
        let working = codexStatus(.working)
        let attention =
            titleFirst
            ? initial.receivingTitle(requiresAction: true, foregroundJob: titleJob)
                .receivingStatus(working, foregroundJob: reportJob)
            : initial.receivingStatus(working, foregroundJob: reportJob)
                .receivingTitle(requiresAction: true, foregroundJob: titleJob)
        #expect(attention.statuses.first?.needsInput == false)
        let sameJob = attention.receivingTitle(requiresAction: true, foregroundJob: reportJob)
        #expect(sameJob.statuses.first?.needsInput == true)
    }

    @Test
    func titleWaitsForTheMatchingReplacementReport() {
        let earlier = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 11)
        let later = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 12)
        let attention = ProgramAttentionState()
            .receivingStatus(codexStatus(.working), foregroundJob: earlier)
            .receivingTitle(requiresAction: true, foregroundJob: later)
        #expect(attention.statuses.first?.needsInput == false)
        let replacement = attention.receivingStatus(codexStatus(.working), foregroundJob: later)
        #expect(replacement.statuses.first?.needsInput == true)
    }

    @Test(arguments: [true, false])
    func aChildUpdateKeepsTheRootsOriginalOwner(ownerKnown: Bool) {
        let first = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 11)
        let later = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 12)
        let owner = ownerKnown ? first : nil
        let child = ProgramStatus(id: "child", state: .working, isAcknowledged: false)
        let attention = ProgramAttentionState()
            .receivingStatus(codexStatus(.working), foregroundJob: owner)
            .receivingStatus(child, foregroundJob: later)
            .receivingTitle(requiresAction: true, foregroundJob: later)
        #expect(attention.statuses.first?.needsInput == false)
        #expect(attention.jobs[later] == nil)
        let original = attention.receivingTitle(requiresAction: true, foregroundJob: owner)
        #expect(original.statuses.first?.needsInput == true)
    }

    @Test
    func shellForegroundCanMatchATitleWithoutOwningAWatch() {
        let shell = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 10)
        let job = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 11)
        let working = codexStatus(.working)
        let attention = ProgramAttentionState().receivingTitle(
            requiresAction: true, foregroundJob: shell)
        let sameGroup = attention.receivingStatus(working, foregroundJob: shell)
        #expect(sameGroup.statuses.first?.needsInput == true)
        #expect(sameGroup.jobs.isEmpty)
        let differentGroup = attention.receivingStatus(working, foregroundJob: job)
        #expect(differentGroup.statuses.first?.needsInput == false)
        #expect(differentGroup.jobs[job] == [1])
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

    private func codexStatus(_ state: ProgramStatus.State) -> ProgramStatus {
        ProgramStatus(id: "", state: state, isAcknowledged: false, app: "codex")
    }
}
