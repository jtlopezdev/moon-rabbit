// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct ProgramStatus: Equatable, Sendable {
    enum State: Sendable {
        case blocked, done, working, idle, error
    }

    let id: String
    let state: State
    private(set) var isAcknowledged: Bool
    let app: String?
    let question: String?
    private var titleRequiresAction = false

    init(
        id: String, state: State, isAcknowledged: Bool, app: String? = nil,
        question: String? = nil
    ) {
        self.id = id
        self.state = state
        self.isAcknowledged = isAcknowledged
        self.app = app
        self.question = question
    }

    var needsInput: Bool { state == .blocked || titleRequiresAction }
    var hasReadyResult: Bool { state == .done && id.isEmpty && !isAcknowledged }
    var isActiveCodexRoot: Bool {
        id.isEmpty && app == "codex" && (state == .working || state == .blocked)
    }
    var canUseCodexTitle: Bool { isActiveCodexRoot && state == .working }
    var tracksForegroundJob: Bool { state == .blocked || canUseCodexTitle }

    var acknowledged: Self {
        var updated = self
        updated.isAcknowledged = true
        return updated
    }

    func consideringCodexTitle(requiresAction: Bool) -> Self {
        // Codex can ask an asynchronous question and continue reporting working.
        guard requiresAction, canUseCodexTitle else { return self }
        var updated = self
        updated.titleRequiresAction = true
        return updated
    }
}

private struct ProgramStatusReport: Equatable, Sendable {
    let status: ProgramStatus
    let revision: UInt64
    let foregroundJob: TerminalForegroundJob?

    var acknowledged: Self {
        Self(status: status.acknowledged, revision: revision, foregroundJob: foregroundJob)
    }
}

struct TerminalForegroundJob: Hashable, Sendable {
    let shellPID: Int32
    let shellGroup: Int32
    let group: Int32

    var isShell: Bool { group == shellGroup }
}

struct ProgramAttentionState: Equatable, Sendable {
    private struct ActionTitle: Equatable, Sendable {
        let foregroundJob: TerminalForegroundJob?
    }

    // Keep the OSC 7501 store bounded, in order of each record's last report.
    private static let maximumReports = 256
    private var reports: [ProgramStatusReport] = []
    private var revision: UInt64 = 0
    private var actionTitle: ActionTitle?

    var statuses: [ProgramStatus] {
        reports.map { report in
            let requiresAction = actionTitle.map { $0.foregroundJob == report.foregroundJob }
            return report.status.consideringCodexTitle(requiresAction: requiresAction == true)
        }
    }

    var jobs: [TerminalForegroundJob: Set<UInt64>] {
        var jobs: [TerminalForegroundJob: Set<UInt64>] = [:]
        for report in reports where report.status.tracksForegroundJob {
            guard let job = report.foregroundJob, !job.isShell else { continue }
            jobs[job, default: []].insert(report.revision)
        }
        return jobs
    }

    func receivingTitle(requiresAction: Bool, foregroundJob: TerminalForegroundJob? = nil) -> Self {
        var updated = self
        updated.actionTitle = requiresAction ? ActionTitle(foregroundJob: foregroundJob) : nil
        return updated
    }

    func acknowledgingResult() -> Self? {
        guard let index = reports.firstIndex(where: \.status.hasReadyResult) else { return nil }
        var updated = self
        updated.reports[index] = reports[index].acknowledged
        return updated
    }

    func receivingStatus(
        _ status: ProgramStatus, foregroundJob: TerminalForegroundJob? = nil
    ) -> Self {
        var updated = self
        // An identical report can carry a new result or belong to a different job.
        updated.revision &+= 1
        updated.reports.removeAll { $0.status.id == status.id }
        if updated.reports.count == Self.maximumReports { updated.reports.removeFirst() }
        updated.reports.append(
            ProgramStatusReport(
                status: status, revision: updated.revision, foregroundJob: foregroundJob))
        return preservingTitle(in: updated)
    }

    func clearingStatus(id: String) -> Self {
        if id.isEmpty { return clearingReports { _ in true }.receivingTitle(requiresAction: false) }
        let descendants = id + "/"
        return clearingReports { $0.status.id == id || $0.status.id.hasPrefix(descendants) }
    }

    func clearingActiveStatuses() -> Self {
        clearingReports { $0.status.state == .working || $0.status.state == .blocked }
            .receivingTitle(requiresAction: false)
    }

    func clearingStatusReports(revisions: Set<UInt64>) -> Self {
        clearingReports { revisions.contains($0.revision) }
    }

    private func clearingReports(where predicate: (ProgramStatusReport) -> Bool) -> Self {
        var updated = self
        updated.reports.removeAll(where: predicate)
        return preservingTitle(in: updated)
    }

    private func preservingTitle(in updated: Self) -> Self {
        guard let actionTitle else { return updated }
        let previousRoot = reports.first { $0.status.id.isEmpty }
        let nextRoot = updated.reports.first { $0.status.id.isEmpty }
        let matchesTitle =
            nextRoot?.status.isActiveCodexRoot == true
            && nextRoot?.foregroundJob == actionTitle.foregroundJob
        if nextRoot?.revision == previousRoot?.revision || matchesTitle { return updated }
        return updated.receivingTitle(requiresAction: false)
    }
}

enum ProgramAttention {
    static func codexTitleRequiresAction(_ title: String) -> Bool {
        let activityTitle = title.dropFirst(title.hasPrefix("● ") ? 2 : 0)
        guard activityTitle.hasPrefix("[ ! ] ") || activityTitle.hasPrefix("[ . ] ") else {
            return false
        }
        let description = activityTitle.dropFirst("[ ! ] ".count)
        return description == "Action Required" || description.hasPrefix("Action Required | ")
    }

    static func needsInput(for records: [ProgramStatus]) -> Bool {
        records.contains(where: \.needsInput)
    }

    static func question(for records: [ProgramStatus]) -> String? {
        records.reversed().lazy.filter { $0.state == .blocked }.compactMap(\.question)
            .compactMap(TerminalAttentionPresentation.questionText).first
    }

    static func nextTab(after current: Int?, in tabsNeedingInput: [Bool]) -> Int? {
        guard let current, tabsNeedingInput.indices.contains(current) else {
            return tabsNeedingInput.firstIndex(of: true)
        }
        return tabsNeedingInput[(current + 1)...].firstIndex(of: true)
            ?? tabsNeedingInput[..<current].firstIndex(of: true)
    }
}
