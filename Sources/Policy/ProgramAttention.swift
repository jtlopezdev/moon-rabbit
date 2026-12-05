// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct ProgramStatus: Sendable {
    enum State: Sendable {
        case blocked, done, working, other
    }

    let id: String
    let state: State
    let isAcknowledged: Bool
    let app: String?

    init(id: String, state: State, isAcknowledged: Bool, app: String? = nil) {
        self.id = id
        self.state = state
        self.isAcknowledged = isAcknowledged
        self.app = app
    }

    var needsInput: Bool { state == .blocked }
    var hasReadyResult: Bool { state == .done && id.isEmpty && !isAcknowledged }
    var isActiveCodexRoot: Bool {
        id.isEmpty && app == "codex" && (state == .working || needsInput)
    }
    var canUseCodexTitle: Bool { isActiveCodexRoot && state == .working }

    var acknowledged: Self { Self(id: id, state: state, isAcknowledged: true, app: app) }

    func consideringCodexTitle(requiresAction: Bool) -> Self {
        // Codex can ask an asynchronous question and continue reporting working.
        guard requiresAction, canUseCodexTitle else { return self }
        return Self(id: id, state: .blocked, isAcknowledged: isAcknowledged, app: app)
    }
}

struct ProgramStatusReport: Sendable {
    let status: ProgramStatus
    let revision: UInt64
    let foregroundJob: TerminalForegroundJob?

    init(status: ProgramStatus, revision: UInt64, foregroundJob: TerminalForegroundJob? = nil) {
        self.status = status
        self.revision = revision
        self.foregroundJob = foregroundJob
    }
}

struct TerminalForegroundJob: Hashable, Sendable {
    let shellPID: Int32
    let shellGroup: Int32
    let group: Int32

    var isShell: Bool { group == shellGroup }
}

struct ProgramAttentionState: Sendable {
    struct ActionTitle: Equatable, Sendable {
        let foregroundJob: TerminalForegroundJob?
    }

    private let reports: [ProgramStatusReport]
    private let acknowledgedResult: UInt64?
    let actionTitle: ActionTitle?

    init(
        reports: [ProgramStatusReport] = [], actionTitle: ActionTitle? = nil,
        acknowledgedResult: UInt64? = nil
    ) {
        self.reports = reports
        self.actionTitle = actionTitle
        self.acknowledgedResult = acknowledgedResult
    }

    var statuses: [ProgramStatus] {
        reports.map { report in
            if report.revision == acknowledgedResult { return report.status.acknowledged }
            let requiresAction = actionTitle.map { $0.foregroundJob == report.foregroundJob }
            return report.status.consideringCodexTitle(requiresAction: requiresAction == true)
        }
    }

    var jobs: [TerminalForegroundJob: Set<UInt64>] {
        var jobs: [TerminalForegroundJob: Set<UInt64>] = [:]
        for report in reports where report.status.needsInput || report.status.canUseCodexTitle {
            guard let job = report.foregroundJob, !job.isShell else { continue }
            jobs[job, default: []].insert(report.revision)
        }
        return jobs
    }

    func receivingTitle(requiresAction: Bool, foregroundJob: TerminalForegroundJob? = nil) -> Self {
        let title = requiresAction ? ActionTitle(foregroundJob: foregroundJob) : nil
        return Self(reports: reports, actionTitle: title, acknowledgedResult: acknowledgedResult)
    }

    func acknowledgingResult() -> Self? {
        guard acknowledgedResult == nil, let result = reports.first(where: \.status.hasReadyResult)
        else { return nil }
        return Self(reports: reports, actionTitle: actionTitle, acknowledgedResult: result.revision)
    }

    func receivingReports(
        _ next: [ProgramStatusReport], reset: Bool = false,
        foregroundJob: TerminalForegroundJob? = nil
    ) -> Self {
        let previous = Dictionary(uniqueKeysWithValues: reports.map { ($0.revision, $0) })
        let received = next.map { report in
            // A repeated revision keeps its receipt-time owner, including an unknown owner.
            let existing = previous[report.revision]
            let job = existing == nil ? foregroundJob : existing?.foregroundJob
            return ProgramStatusReport(
                status: report.status, revision: report.revision, foregroundJob: job)
        }
        let previousRoot = reports.first { $0.status.id.isEmpty }
        let nextRoot = received.first { $0.status.id.isEmpty }
        let rootChanged = nextRoot?.revision != previousRoot?.revision
        let matchesTitle =
            nextRoot?.status.isActiveCodexRoot == true
            && nextRoot?.foregroundJob == actionTitle?.foregroundJob
        let keepsTitle = !reset && (!rootChanged || matchesTitle)
        return Self(
            reports: received, actionTitle: keepsTitle ? actionTitle : nil,
            acknowledgedResult: rootChanged ? nil : acknowledgedResult)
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

    static func nextTab(after current: Int?, in tabsNeedingInput: [Bool]) -> Int? {
        guard let current, tabsNeedingInput.indices.contains(current) else {
            return tabsNeedingInput.firstIndex(of: true)
        }
        return tabsNeedingInput[(current + 1)...].firstIndex(of: true)
            ?? tabsNeedingInput[..<current].firstIndex(of: true)
    }
}
