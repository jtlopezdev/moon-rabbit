// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftTerm
import Synchronization

extension ProgramStatus {
    fileprivate init(_ record: TerminalProgramStatus) {
        let state: ProgramStatus.State =
            switch record.state {
            case .blocked: .blocked
            case .done: .done
            case .working: .working
            case .idle: .idle
            case .error: .error
            }
        self.init(id: record.id, state: state, isAcknowledged: false, app: record.app)
    }
}

@MainActor
final class TerminalProgramAttention {
    private weak var terminal: LocalProcessTerminalView?
    private let reports = TerminalAttentionReports()
    private var task: Task<Void, Never>?

    var programStatuses: [ProgramStatus] { reports.programStatuses }

    init(terminal: LocalProcessTerminalView) {
        self.terminal = terminal
        let readForeground = terminal.process.makeForegroundProcessReader()
        let foregroundJob: @Sendable () -> TerminalForegroundJob? = {
            readForeground().map { process in
                TerminalForegroundJob(
                    shellPID: process.shellPID, shellGroup: process.shellGroup,
                    group: process.foregroundGroup)
            }
        }
        terminal.setTerminalTitleReceiptHandler { [reports] title in
            let requiresAction = ProgramAttention.codexTitleRequiresAction(title)
            reports.observeTitle(
                requiresAction: requiresAction,
                foregroundJob: requiresAction ? foregroundJob() : nil)
        }
        terminal.setProgramStatusChangeHandler { [reports] change in
            reports.observe(change, foregroundJob: foregroundJob)
        }
        terminal.setUserInputReceiptHandler { [reports] in
            reports.acknowledgeResult()
        }
    }

    func takeTitleAttentionChange() -> Bool { reports.takeTitleAttentionChange() }

    func watch() {
        guard reports.shouldWatch else {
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
            terminal.updateHostProgramStatus {
                job.shellHasForeground(terminal.process) && reports.clear(revisions: revisions)
            }
        }
        if !reports.jobs.isEmpty { return true }
        stop()
        return false
    }
}

private final class TerminalAttentionReports: Sendable {
    private struct State: Sendable {
        var attention = ProgramAttentionState()
        var titleAttentionChanged = false
    }

    private let state = Mutex(State())

    var jobs: [TerminalForegroundJob: Set<UInt64>] { state.withLock { $0.attention }.jobs }
    var programStatuses: [ProgramStatus] { state.withLock { $0.attention }.statuses }

    var shouldWatch: Bool {
        let snapshot = state.withLock { $0.attention }
        return !snapshot.jobs.isEmpty
            && ProgramAttention.needsInput(for: snapshot.statuses)
    }

    func observeTitle(requiresAction: Bool, foregroundJob: TerminalForegroundJob?) {
        state.withLock { state in
            let updated = state.attention.receivingTitle(
                requiresAction: requiresAction, foregroundJob: foregroundJob)
            guard updated.actionTitle != state.attention.actionTitle else { return }
            state.attention = updated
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

    func acknowledgeResult() -> Bool {
        state.withLock { state in
            guard let updated = state.attention.acknowledgingResult() else { return false }
            state.attention = updated
            return true
        }
    }

    func observe(
        _ change: TerminalProgramStatusChange, foregroundJob: () -> TerminalForegroundJob?
    ) -> Bool {
        switch change {
        case .report(let record):
            let job = foregroundJob()
            return update { $0.receivingStatus(ProgramStatus(record), foregroundJob: job) }
        case .clear(let id):
            return update { $0.clearingStatus(id: id) }
        case .clearActive:
            return update { $0.clearingActiveStatuses() }
        }
    }

    func clear(revisions: Set<UInt64>) -> Bool {
        update { $0.clearingStatusReports(revisions: revisions) }
    }

    private func update(_ reduce: (ProgramAttentionState) -> ProgramAttentionState) -> Bool {
        state.withLock { state in
            let updated = reduce(state.attention)
            guard updated != state.attention else { return false }
            state.attention = updated
            return true
        }
    }
}
