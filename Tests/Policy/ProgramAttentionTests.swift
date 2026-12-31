import Testing

@testable import MoonRabbit

private typealias Job = TerminalForegroundJob

private func status(_ state: ProgramStatus.State, id: String = "", app: String? = nil)
    -> ProgramStatus
{
    ProgramStatus(id: id, state: state, isAcknowledged: false, app: app)
}

struct ProgramAttentionTests {
    @Test
    func recognizesExplicitBlocksAtAnyRecordDepth() {
        let blocked = status(.blocked, id: "question")
        let idle = status(.idle)
        expectPolicy(
            ProgramAttention.needsInput,
            ([], false), ([idle], false), ([status(.blocked)], true),
            ([idle, blocked], true), ([blocked, idle], true))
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
        let report = status(state, id: id, app: app)
        let titled = report.consideringCodexTitle(requiresAction: true)
        #expect(titled.needsInput == canUseTitle)
        let acknowledged = titled.acknowledged
        #expect(acknowledged.isAcknowledged && acknowledged.needsInput == canUseTitle)
        #expect(acknowledged.id == id && acknowledged.state == state && acknowledged.app == app)
        #expect(!report.consideringCodexTitle(requiresAction: false).needsInput)
    }

    @Test
    func showsOnlyAnUnacknowledgedRootResult() {
        #expect(status(.done).hasReadyResult)
        #expect(!status(.done, id: "worker").hasReadyResult)
        #expect(!status(.idle).hasReadyResult)
        #expect(!ProgramStatus(id: "", state: .done, isAcknowledged: true).hasReadyResult)
    }
}

extension ProgramAttentionState {
    fileprivate func codex(_ state: ProgramStatus.State, _ owner: Job? = nil) -> Self {
        receivingStatus(status(state, app: "codex"), foregroundJob: owner)
    }

    fileprivate func actionTitle(_ owner: Job? = nil) -> Self {
        receivingTitle(requiresAction: true, foregroundJob: owner)
    }

    fileprivate var firstNeedsInput: Bool? { statuses.first?.needsInput }
}

struct ProgramAttentionStateTests {
    private let initial = ProgramAttentionState()
    private let jobA = Job(shellPID: 10, shellGroup: 10, group: 11)
    private let jobB = Job(shellPID: 10, shellGroup: 10, group: 12)

    @Test
    func inputAcknowledgesOnlyTheCurrentRootResult() throws {
        let beforeResult = initial.receivingStatus(status(.working, id: "worker"))
        #expect(beforeResult.acknowledgingResult() == nil)

        let acknowledged = try #require(beforeResult.codex(.done).acknowledgingResult())
        #expect(acknowledged.acknowledgingResult() == nil)
        let settled = acknowledged.clearingActiveStatuses()
        #expect(settled.statuses.first?.hasReadyResult == false)
        #expect(settled.codex(.done).statuses.first?.hasReadyResult == true)
    }

    private func working(titleFirst: Bool, title: Job? = nil, report: Job? = nil)
        -> ProgramAttentionState
    {
        titleFirst
            ? initial.actionTitle(title).codex(.working, report)
            : initial.codex(.working, report).actionTitle(title)
    }

    @Test(arguments: [true, false])
    func appliesActionTitleInEitherReceiptOrder(titleFirst: Bool) {
        let attention = working(titleFirst: titleFirst)
        #expect(attention.firstNeedsInput == true)
        #expect(attention.receivingTitle(requiresAction: false).firstNeedsInput == false)
    }

    @Test(arguments: [ProgramStatus.State.done, .idle])
    func firstInactiveRootSupersedesPendingTitle(state: ProgramStatus.State) {
        #expect(initial.actionTitle().codex(state).codex(.working).firstNeedsInput == false)
    }

    @Test
    func childUpdatePreservesATitleForTheNextRoot() {
        let child = status(.working, id: "child", app: "codex")
        let attention = initial.codex(.done).actionTitle().receivingStatus(child).codex(.working)
        #expect(attention.firstNeedsInput == false)
        #expect(attention.statuses.last?.needsInput == true)
    }

    @Test
    func clearingTheRootOrAllActiveWorkDiscardsThePendingTitle() {
        let full = initial.codex(.working).receivingStatus(status(.blocked, id: "child"))
        for state in [initial, full] {
            let pending = state.actionTitle()
            for cleared in [pending.clearingStatus(id: ""), pending.clearingActiveStatuses()] {
                #expect(cleared.statuses.isEmpty)
                #expect(cleared.codex(.working).statuses == [status(.working, app: "codex")])
            }
        }
    }

    @Test
    func reportLimitUsesUpdateOrderAndClearingRemovesOnlyTheRequestedSubtree() {
        let branch = status(.blocked, id: "job10/worker")
        let statuses = (0..<256).map { status(.working, id: "job\($0)") }
        let full = statuses.reduce(initial.receivingStatus(branch)) { $0.receivingStatus($1) }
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
}

extension ProgramAttentionStateTests {
    @Test
    func cleanupRemovesOnlyTheReportOwnedByTheExitedJob() throws {
        let blocked = initial.codex(.working, jobA).actionTitle(jobA)
        let child = status(.blocked, id: "child")
        let other = status(.blocked, id: "other")
        let reports = blocked.receivingStatus(child, foregroundJob: jobA).receivingStatus(
            other, foregroundJob: jobB)
        let owned = try #require(reports.jobs[jobA])
        #expect(owned == [1, 2])
        #expect(reports.clearingStatusReports(revisions: owned).statuses == [other])
        #expect(reports.clearingActiveStatuses().statuses.isEmpty)

        let revisions = try #require(blocked.jobs[jobA])
        let cleared = blocked.clearingStatusReports(revisions: revisions)
        #expect(cleared.codex(.working, jobA).firstNeedsInput == false)

        let replacement = blocked.codex(.working, jobA)
        #expect(replacement.clearingStatusReports(revisions: revisions) == replacement)
    }

    @Test
    func onlyAnotherJobsTitleSurvivesRemovalOfTheExitedRoot() throws {
        let blocked = initial.codex(.blocked, jobA)
        let revisions = try #require(blocked.jobs[jobA])
        let unowned = blocked.actionTitle().clearingStatusReports(revisions: revisions)
        #expect(unowned.codex(.working).firstNeedsInput == false)

        let title = blocked.actionTitle(jobB)
        let pending = title.clearingStatusReports(revisions: revisions)
        #expect(pending.statuses.isEmpty && pending.jobs.isEmpty)
        let replacement = pending.codex(.working, jobB)
        #expect(replacement.firstNeedsInput == true)

        let early = blocked.clearingStatusReports(revisions: revisions).actionTitle(jobB)
        #expect(replacement == early.codex(.working, jobB))
        #expect(
            replacement == title.codex(.working, jobB).clearingStatusReports(revisions: revisions))
    }

    @Test(arguments: [true, false])
    func evictingTheRootPreservesOnlyAnotherJobsActionTitle(ownerKnown: Bool) {
        let root = initial.codex(.blocked, ownerKnown ? jobA : nil)
        let full = (0..<255).reduce(root) { $0.receivingStatus(status(.idle, id: "job\($1)")) }
        let child = status(.idle, id: "new")
        for job in [jobB, jobA, nil] {
            let evicted = full.actionTitle(job).receivingStatus(child)
            #expect(evicted.statuses.count == 256 && evicted.statuses.first?.id == "job0")
            let replacement = evicted.codex(.working, job)
            #expect(replacement.statuses.last?.needsInput == (ownerKnown && job == jobB))
        }
    }

    @Test(arguments: [true, false])
    func mismatchedForegroundJobsKeepTheRootWorking(titleFirst: Bool) {
        let attention = working(titleFirst: titleFirst, title: jobA, report: jobB)
        #expect(attention.firstNeedsInput == false)
        #expect(attention.actionTitle(jobB).firstNeedsInput == true)
    }

    @Test
    func titleWaitsForTheMatchingReplacementReport() {
        let attention = initial.codex(.working, jobA).actionTitle(jobB)
        #expect(attention.firstNeedsInput == false)
        let replacement = attention.codex(.working, jobB)
        #expect(replacement.firstNeedsInput == true)
        #expect(replacement.codex(.blocked, jobB).codex(.working, jobB).firstNeedsInput == true)

        for state in [attention, replacement] {
            #expect(state.codex(.working, jobA).codex(.working, jobB).firstNeedsInput == false)
        }
    }

    @Test(arguments: [true, false])
    func aChildUpdateKeepsTheRootsOriginalOwner(ownerKnown: Bool) {
        let owner = ownerKnown ? jobA : nil
        let child = status(.working, id: "child")
        let attention = initial.codex(.working, owner).receivingStatus(child, foregroundJob: jobB)
            .actionTitle(jobB)
        #expect(attention.firstNeedsInput == false)
        #expect(attention.jobs[jobB] == nil)
        #expect(attention.actionTitle(owner).firstNeedsInput == true)
    }

    @Test
    func shellForegroundCanMatchATitleWithoutOwningAWatch() {
        let shell = Job(shellPID: 10, shellGroup: 10, group: 10)
        let attention = initial.actionTitle(shell)
        let sameGroup = attention.codex(.working, shell)
        #expect(sameGroup.firstNeedsInput == true)
        #expect(sameGroup.jobs.isEmpty)
        let differentGroup = attention.codex(.working, jobA)
        #expect(differentGroup.firstNeedsInput == false)
        #expect(differentGroup.jobs[jobA] == [1])
    }
}
