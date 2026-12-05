// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftTerm
import Synchronization

extension ProgramStatus {
    fileprivate init(_ record: TerminalProgramStatus) {
        let state: State =
            switch record.state {
            case .blocked: .blocked
            case .done: .done
            case .working: .working
            case .idle, .error: .other
            }
        self.init(
            id: record.id, state: state, isAcknowledged: record.isAcknowledged, app: record.app)
    }
}

@MainActor
final class TerminalProgramAttention {
    private weak var terminal: LocalProcessTerminalView?
    private let reports = TerminalAttentionReports()
    private var task: Task<Void, Never>?

    var programStatuses: [ProgramStatus] {
        let records = terminal?.programStatusRecords ?? []
        let titleRevision = reports.titleAttentionRevision
        return records.map { record in
            ProgramStatus(record).consideringCodexTitle(
                requiresAction: record.reportRevision == titleRevision)
        }
    }

    init(terminal: LocalProcessTerminalView) {
        self.terminal = terminal
        let readForeground = terminal.process.makeForegroundProcessReader()
        terminal.setTerminalTitleReceiptHandler { [reports] title in
            reports.observeTitle(title)
        }
        terminal.setProgramStatusReceiptHandler { [reports] records in
            reports.observe(records) {
                guard let process = readForeground(), process.foregroundGroup != process.shellGroup
                else { return nil }
                return TerminalForegroundJob(
                    shellPID: process.shellPID, shellGroup: process.shellGroup,
                    group: process.foregroundGroup)
            }
        }
    }

    func takeTitleAttentionChange() -> Bool { reports.takeTitleAttentionChange() }

    func watch() {
        guard reports.hasOwnedReports, ProgramAttention.needsInput(for: programStatuses) else {
            stop()
            return
        }
        guard task == nil else { return }
        task = Task { [weak self] in
            // Stock zsh does not tell the terminal when it returns to its prompt.
            let interval: Duration = .milliseconds(250)
            while (try? await Task.sleep(for: interval, tolerance: .milliseconds(50))) != nil {
                guard self?.poll() == true else { return }
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    private func poll() -> Bool {
        guard let terminal else { return false }
        // A suspended job also returns the foreground to zsh. Its group still exists.
        for (job, revisions) in reports.jobs where job.hasExited {
            _ = terminal.clearProgramStatusReports(revisions: revisions) {
                job.shellHasForeground(terminal.process)
            }
        }
        if reports.hasOwnedReports { return true }
        stop()
        return false
    }
}

private final class TerminalAttentionReports: Sendable {
    private struct State: Sendable {
        var observed: Set<UInt64> = []
        var jobs: [TerminalForegroundJob: Set<UInt64>] = [:]
        var codexRootRevision: UInt64?
        var titleRequiresAction = false
        var titleAttentionChanged = false
    }

    private let state = Mutex(State())

    var hasOwnedReports: Bool { state.withLock { !$0.jobs.isEmpty } }
    var jobs: [TerminalForegroundJob: Set<UInt64>] { state.withLock { $0.jobs } }
    var titleAttentionRevision: UInt64? {
        state.withLock { $0.titleRequiresAction ? $0.codexRootRevision : nil }
    }

    func observeTitle(_ title: String) {
        let requiresAction = ProgramAttention.codexTitleRequiresAction(title)
        state.withLock { state in
            guard state.titleRequiresAction != requiresAction else { return }
            state.titleRequiresAction = requiresAction
            state.titleAttentionChanged = true
        }
    }

    func takeTitleAttentionChange() -> Bool {
        state.withLock { state in
            let changed = state.titleAttentionChanged
            state.titleAttentionChanged = false
            return changed
        }
    }

    func observe(_ records: [TerminalProgramStatus], foregroundJob: () -> TerminalForegroundJob?) {
        let revisions = Set(
            records.lazy.filter {
                let status = ProgramStatus($0)
                return status.needsInput || status.canUseCodexTitle
            }.map(\.reportRevision))
        let codexRootRevision = records.first { ProgramStatus($0).isActiveCodexRoot }?
            .reportRevision
        state.withLock { state in
            if state.codexRootRevision != nil, codexRootRevision == nil {
                state.titleRequiresAction = false
            }
            state.codexRootRevision = codexRootRevision
            let newReports = revisions.subtracting(state.observed)
            state.observed = revisions
            state.jobs = state.jobs.compactMapValues { reports in
                let remaining = reports.intersection(revisions)
                return remaining.isEmpty ? nil : remaining
            }
            // Sample the PTY at parse time. A later foreground change cannot
            // establish or transfer ownership of an existing report.
            guard !newReports.isEmpty, let job = foregroundJob() else { return }
            state.jobs[job, default: []].formUnion(newReports)
        }
    }
}
