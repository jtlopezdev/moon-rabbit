// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftTerm
import Synchronization

extension ProgramStatus {
    init(_ record: TerminalProgramStatus) {
        let state: State =
            switch record.state {
            case .blocked: .blocked
            case .done: .done
            case .idle, .working, .error: .other
            }
        self.init(id: record.id, state: state, isAcknowledged: record.isAcknowledged)
    }
}

@MainActor
final class TerminalProgramAttention {
    private weak var terminal: LocalProcessTerminalView?
    private let blockedReports = TerminalBlockedReports()
    private var task: Task<Void, Never>?

    init(terminal: LocalProcessTerminalView) {
        self.terminal = terminal
        let readForeground = terminal.process.makeForegroundProcessReader()
        terminal.setProgramStatusReceiptHandler { [blockedReports] records in
            blockedReports.observe(records) {
                guard let process = readForeground(), process.foregroundGroup != process.shellGroup
                else { return nil }
                return TerminalForegroundJob(
                    shellPID: process.shellPID, shellGroup: process.shellGroup,
                    group: process.foregroundGroup)
            }
        }
    }

    func watch() {
        guard blockedReports.hasOwnedReports else {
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
        for (job, revisions) in blockedReports.jobs where job.hasExited {
            _ = terminal.clearProgramStatusReports(revisions: revisions) {
                job.shellHasForeground(terminal.process)
            }
        }
        if blockedReports.hasOwnedReports { return true }
        stop()
        return false
    }
}

private final class TerminalBlockedReports: Sendable {
    private struct State: Sendable {
        var observed: Set<UInt64> = []
        var jobs: [TerminalForegroundJob: Set<UInt64>] = [:]
    }

    private let state = Mutex(State())

    var hasOwnedReports: Bool { state.withLock { !$0.jobs.isEmpty } }
    var jobs: [TerminalForegroundJob: Set<UInt64>] { state.withLock { $0.jobs } }

    func observe(_ records: [TerminalProgramStatus], foregroundJob: () -> TerminalForegroundJob?) {
        let revisions = Set(
            records.lazy.filter { $0.state == .blocked }.map(\.reportRevision))
        state.withLock { state in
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
