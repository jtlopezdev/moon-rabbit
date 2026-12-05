import Testing

@testable import MoonRabbit

struct ProgramAttentionTests {
    @Test
    func recognizesExplicitBlocksAtAnyRecordDepth() {
        let blocked = ProgramStatus(id: "question", state: .blocked, isAcknowledged: false)
        let root = ProgramStatus(id: "", state: .blocked, isAcknowledged: false)
        let working = ProgramStatus(id: "", state: .other, isAcknowledged: false)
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
        ("", "codex", .other, false),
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
        #expect(!ProgramStatus(id: "", state: .other, isAcknowledged: false).hasReadyResult)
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
        let child = ProgramStatusReport(
            status: ProgramStatus(id: "worker", state: .done, isAcknowledged: false), revision: 1)
        let first = codexReport(.done, revision: 2)
        let beforeResult = ProgramAttentionState().receivingReports([child])
        #expect(beforeResult.acknowledgingResult() == nil)

        let ready = beforeResult.receivingReports([child, first])
        let acknowledged = try #require(ready.acknowledgingResult())
        #expect(acknowledged.acknowledgingResult() == nil)
        let settled = acknowledged.receivingTitle(requiresAction: false)
            .receivingReports([first], reset: true)
        #expect(settled.statuses.first?.hasReadyResult == false)

        let replacement = settled.receivingReports([codexReport(.done, revision: 3)])
        #expect(replacement.statuses.first?.hasReadyResult == true)
    }

    @Test(arguments: [true, false])
    func appliesActionTitleInEitherReceiptOrder(titleFirst: Bool) {
        let initial = ProgramAttentionState()
        let working = codexReport(.working, revision: 1)
        let attention =
            titleFirst
            ? initial.receivingTitle(requiresAction: true).receivingReports([working])
            : initial.receivingReports([working]).receivingTitle(requiresAction: true)
        #expect(attention.statuses.first?.state == .blocked)
        #expect(attention.receivingTitle(requiresAction: false).statuses.first?.state == .working)
    }

    @Test(arguments: [ProgramStatus.State.done, .other])
    func firstInactiveRootSupersedesPendingTitle(state: ProgramStatus.State) {
        let attention = ProgramAttentionState().receivingTitle(requiresAction: true)
        let ended = attention.receivingReports([codexReport(state, revision: 1)])
        let next = ended.receivingReports([codexReport(.working, revision: 2)])
        #expect(next.statuses.first?.state == .working)
    }

    @Test
    func childUpdatePreservesATitleForTheNextRoot() {
        let done = codexReport(.done, revision: 1)
        let child = ProgramStatusReport(
            status: ProgramStatus(
                id: "child", state: .working, isAcknowledged: false, app: "codex"),
            revision: 2)
        let attention = ProgramAttentionState().receivingReports([done])
            .receivingTitle(requiresAction: true)
            .receivingReports([done, child])
            .receivingReports([codexReport(.working, revision: 3), child])
        #expect(attention.statuses.first?.state == .blocked)
        #expect(attention.statuses.last?.state == .working)
    }

    @Test
    func removingAnActiveRootClearsItsTitle() {
        let attention = ProgramAttentionState()
            .receivingReports([codexReport(.working, revision: 1)])
            .receivingTitle(requiresAction: true)
            .receivingReports([])
            .receivingReports([codexReport(.working, revision: 2)])
        #expect(attention.statuses.first?.state == .working)
    }

    @Test
    func resettingAnEmptySnapshotClearsPendingAttention() {
        let attention = ProgramAttentionState()
            .receivingTitle(requiresAction: true)
            .receivingReports([], reset: true)
            .receivingReports([codexReport(.working, revision: 1)])
        #expect(attention.statuses.first?.state == .working)
    }

    @Test(arguments: [true, false])
    func mismatchedForegroundJobsKeepTheRootWorking(titleFirst: Bool) {
        let initial = ProgramAttentionState()
        let titleJob = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 11)
        let reportJob = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 12)
        let working = codexReport(.working, revision: 1)
        let attention =
            titleFirst
            ? initial.receivingTitle(requiresAction: true, foregroundJob: titleJob)
                .receivingReports([working], foregroundJob: reportJob)
            : initial.receivingReports([working], foregroundJob: reportJob)
                .receivingTitle(requiresAction: true, foregroundJob: titleJob)
        #expect(attention.statuses.first?.state == .working)
        let sameJob = attention.receivingTitle(requiresAction: true, foregroundJob: reportJob)
        #expect(sameJob.statuses.first?.state == .blocked)
    }

    @Test
    func titleWaitsForTheMatchingReplacementReport() {
        let earlier = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 11)
        let later = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 12)
        let attention = ProgramAttentionState()
            .receivingReports([codexReport(.working, revision: 1)], foregroundJob: earlier)
            .receivingTitle(requiresAction: true, foregroundJob: later)
        #expect(attention.statuses.first?.state == .working)
        let replacement = attention.receivingReports(
            [codexReport(.working, revision: 2)], foregroundJob: later)
        #expect(replacement.statuses.first?.state == .blocked)
    }

    @Test(arguments: [true, false])
    func repeatedRevisionKeepsTheOriginalOwner(ownerKnown: Bool) {
        let first = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 11)
        let later = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 12)
        let owner = ownerKnown ? first : nil
        let working = codexReport(.working, revision: 1)
        let attention = ProgramAttentionState().receivingReports([working], foregroundJob: owner)
            .receivingReports([working], foregroundJob: later)
            .receivingTitle(requiresAction: true, foregroundJob: later)
        #expect(attention.statuses.first?.state == .working)
        #expect(attention.jobs[later] == nil)
        let original = attention.receivingTitle(requiresAction: true, foregroundJob: owner)
        #expect(original.statuses.first?.state == .blocked)
    }

    @Test
    func shellForegroundCanMatchATitleWithoutOwningAWatch() {
        let shell = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 10)
        let job = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 11)
        let working = codexReport(.working, revision: 1)
        let attention = ProgramAttentionState().receivingTitle(
            requiresAction: true, foregroundJob: shell)
        let sameGroup = attention.receivingReports([working], foregroundJob: shell)
        #expect(sameGroup.statuses.first?.state == .blocked)
        #expect(sameGroup.jobs.isEmpty)
        let differentGroup = attention.receivingReports([working], foregroundJob: job)
        #expect(differentGroup.statuses.first?.state == .working)
        #expect(differentGroup.jobs[job] == [1])
    }

    private func codexReport(_ state: ProgramStatus.State, revision: UInt64) -> ProgramStatusReport
    {
        ProgramStatusReport(
            status: ProgramStatus(id: "", state: state, isAcknowledged: false, app: "codex"),
            revision: revision)
    }

}
