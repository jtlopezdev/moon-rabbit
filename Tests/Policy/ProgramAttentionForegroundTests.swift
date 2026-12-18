import Testing

@testable import MoonRabbit

extension ProgramAttentionStateTests {
    @Test
    func cleanupRemovesOnlyTheReportOwnedByTheExitedJob() throws {
        let job = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 11)
        let working = codexStatus(.working)
        let blocked = ProgramAttentionState().receivingStatus(working, foregroundJob: job)
            .receivingTitle(requiresAction: true, foregroundJob: job)
        let child = ProgramStatus(id: "child", state: .blocked, isAcknowledged: false)
        let other = ProgramStatus(id: "other", state: .blocked, isAcknowledged: false)
        let otherJob = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 12)
        let reports = blocked.receivingStatus(child, foregroundJob: job)
            .receivingStatus(other, foregroundJob: otherJob)
        let owned = try #require(reports.jobs[job])
        #expect(owned == [1, 2])
        #expect(reports.clearingStatusReports(revisions: owned).statuses == [other])
        #expect(reports.clearingActiveStatuses().statuses.isEmpty)

        let revisions = try #require(blocked.jobs[job])
        let cleared = blocked.clearingStatusReports(revisions: revisions)
        #expect(
            cleared.receivingStatus(working, foregroundJob: job).statuses.first?.needsInput == false
        )

        let replacement = blocked.receivingStatus(working, foregroundJob: job)
        #expect(replacement.clearingStatusReports(revisions: revisions) == replacement)
    }

    @Test
    func removingAnExitedRootDoesNotForgetAnotherJobsPendingTitle() throws {
        let old = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 11)
        let next = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 12)
        let blocked = ProgramAttentionState().receivingStatus(
            codexStatus(.blocked), foregroundJob: old)
        let revisions = try #require(blocked.jobs[old])
        let title = blocked.receivingTitle(requiresAction: true, foregroundJob: next)
        let pending = title.clearingStatusReports(revisions: revisions)
        #expect(pending.statuses.isEmpty && pending.jobs.isEmpty)
        let working = codexStatus(.working)
        let replacement = pending.receivingStatus(working, foregroundJob: next)
        #expect(replacement.statuses.first?.needsInput == true)

        let early = blocked.clearingStatusReports(revisions: revisions)
            .receivingTitle(requiresAction: true, foregroundJob: next)
            .receivingStatus(working, foregroundJob: next)
        let late = title.receivingStatus(working, foregroundJob: next)
            .clearingStatusReports(revisions: revisions)
        #expect(replacement == early)
        #expect(replacement == late)
    }

    @Test
    func removingAnExitedRootDiscardsATitleWithoutAKnownOwner() throws {
        let old = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 11)
        let title = ProgramAttentionState().receivingStatus(
            codexStatus(.blocked), foregroundJob: old
        )
        .receivingTitle(requiresAction: true)
        let revisions = try #require(title.jobs[old])
        let replacement = title.clearingStatusReports(revisions: revisions)
            .receivingStatus(codexStatus(.working))
        #expect(replacement.statuses.first?.needsInput == false)
    }

    @Test(arguments: [true, false])
    func evictingTheRootPreservesOnlyAnotherJobsActionTitle(ownerKnown: Bool) {
        let old = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 11)
        let next = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 12)
        let root = ProgramAttentionState().receivingStatus(
            codexStatus(.blocked), foregroundJob: ownerKnown ? old : nil)
        let full = (0..<255).reduce(root) { state, index in
            state.receivingStatus(
                ProgramStatus(id: "job\(index)", state: .idle, isAcknowledged: false))
        }
        let child = ProgramStatus(id: "new", state: .idle, isAcknowledged: false)
        let working = codexStatus(.working)
        for job in [next, old, nil] {
            let evicted = full.receivingTitle(requiresAction: true, foregroundJob: job)
                .receivingStatus(child)
            #expect(evicted.statuses.count == 256 && evicted.statuses.first?.id == "job0")
            let replacement = evicted.receivingStatus(working, foregroundJob: job)
            #expect(replacement.statuses.last?.needsInput == (ownerKnown && job == next))
        }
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

        let waiting = replacement.receivingStatus(codexStatus(.blocked), foregroundJob: later)
        let resumed = waiting.receivingStatus(codexStatus(.working), foregroundJob: later)
        #expect(resumed.statuses.first?.needsInput == true)

        for state in [attention, replacement] {
            let displaced = state.receivingStatus(codexStatus(.working), foregroundJob: earlier)
            let returned = displaced.receivingStatus(codexStatus(.working), foregroundJob: later)
            #expect(returned.statuses.first?.needsInput == false)
        }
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
}
