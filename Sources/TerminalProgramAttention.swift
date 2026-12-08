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
    private let reports: TerminalAttentionReports
    private var task: Task<Void, Never>?

    var programStatuses: [ProgramStatus] { reports.programStatuses }
    var attentionEpisodes: [TerminalTabIndicator: UInt64] { reports.attentionEpisodes }

    init(
        terminal: LocalProcessTerminalView,
        foregroundJob: @escaping @Sendable () -> TerminalForegroundJob?
    ) {
        self.terminal = terminal
        reports = TerminalAttentionReports(foregroundJob: foregroundJob)
        terminal.setHostEventReceiver(reports)
    }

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

    func close() {
        stop()
        // Discard late reports without reactivating SwiftTerm's store.
        terminal?.setHostEventReceiver(DiscardingTerminalHostEvents())
    }

    private func poll() -> Bool {
        guard let terminal else { return false }
        // Suspended pipelines keep their process group. A departed group may hand the PTY
        // straight to the shell's next command before this poll runs.
        for (job, revisions) in reports.jobs where job.hasExited {
            terminal.updateHostProgramStatus {
                reports.clear(revisions: revisions)
            }
        }
        if !reports.jobs.isEmpty { return true }
        stop()
        return false
    }
}

private struct DiscardingTerminalHostEvents: TerminalHostEventReceiver {
    func receive(_: TerminalHostEvent) -> Bool { false }
}

private final class TerminalAttentionReports: TerminalHostEventReceiver {
    private let state = Mutex((program: ProgramAttentionState(), episodes: AttentionEpisodes()))
    private let foregroundJob: @Sendable () -> TerminalForegroundJob?

    init(foregroundJob: @escaping @Sendable () -> TerminalForegroundJob?) {
        self.foregroundJob = foregroundJob
    }

    var jobs: [TerminalForegroundJob: Set<UInt64>] { state.withLock { $0.program }.jobs }
    var programStatuses: [ProgramStatus] { state.withLock { $0.program }.statuses }
    var attentionEpisodes: [TerminalTabIndicator: UInt64] { state.withLock { $0.episodes.current } }

    var shouldWatch: Bool {
        let snapshot = state.withLock { $0 }
        return snapshot.episodes.current[.needsInput] != nil && !snapshot.program.jobs.isEmpty
    }

    func receive(_ event: TerminalHostEvent) -> Bool {
        switch event {
        case .title(let title):
            let requiresAction = ProgramAttention.codexTitleRequiresAction(title)
            let job = requiresAction ? foregroundJob() : nil
            return update { $0.receivingTitle(requiresAction: requiresAction, foregroundJob: job) }
        case .programStatus(let change):
            return observe(change)
        case .userInput:
            return update { $0.acknowledgingResult() }
        }
    }

    private func observe(_ change: TerminalProgramStatusChange) -> Bool {
        switch change {
        case .report(let record):
            let status = ProgramStatus(record)
            let job = status.tracksForegroundJob ? foregroundJob() : nil
            return update { $0.receivingStatus(status, foregroundJob: job) }
        case .clear(let id):
            return update { $0.clearingStatus(id: id) }
        case .clearActive:
            return update { $0.clearingActiveStatuses() }
        }
    }

    func clear(revisions: Set<UInt64>) -> Bool {
        update { $0.clearingStatusReports(revisions: revisions) }
    }

    private func update(_ reduce: (ProgramAttentionState) -> ProgramAttentionState?) -> Bool {
        state.withLock { state in
            guard let updated = reduce(state.program), updated != state.program else {
                return false
            }
            state = (updated, state.episodes.observing(updated.statuses))
            return true
        }
    }
}
