import SwiftTerm

extension AgentStatus {
    init(_ record: TerminalProgramStatus) {
        self.init(application: record.effectiveApp, isBlocked: record.state == .blocked)
    }
}

@MainActor
final class TerminalAgentAttention {
    private weak var terminal: LocalProcessTerminalView?
    private var reportedRevisions: Set<UInt64> = []
    private var jobs: [TerminalForegroundJob: Set<UInt64>] = [:]
    private var task: Task<Void, Never>?

    init(terminal: LocalProcessTerminalView) {
        self.terminal = terminal
    }

    func watch(_ records: [TerminalProgramStatus]) {
        let revisions = Set(
            records.lazy.filter { AgentStatus($0).needsInput }.map(\.reportRevision))
        let newReports = revisions.subtracting(reportedRevisions)
        reportedRevisions = Set(records.map(\.reportRevision))
        jobs = jobs.compactMapValues { reports in
            let remaining = reports.intersection(revisions)
            return remaining.isEmpty ? nil : remaining
        }
        // A foreground change does not transfer ownership of existing reports.
        if !newReports.isEmpty, let job = terminal?.process.foregroundJob() {
            jobs[job, default: []].formUnion(newReports)
        }
        updatePolling()
    }

    func stop() {
        reportedRevisions.removeAll()
        jobs.removeAll()
        updatePolling()
    }

    private func updatePolling() {
        guard !jobs.isEmpty else {
            task?.cancel()
            task = nil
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

    private func poll() -> Bool {
        guard let terminal else { return false }
        // A suspended job also returns the foreground to zsh. Its group still exists.
        for (job, revisions) in jobs where job.hasExited {
            let shellHasForeground = terminal.clearProgramStatusReports(revisions: revisions) {
                job.shellHasForeground(terminal.process)
            }
            if shellHasForeground { jobs.removeValue(forKey: job) }
        }
        updatePolling()
        return !jobs.isEmpty
    }
}
