// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Synchronization

final class TerminalInputTarget: Sendable {
    private let job: TerminalForegroundJob
    private let watch: TerminalProcessWatch

    fileprivate init?(_ job: TerminalForegroundJob) {
        guard let watch = TerminalProcessWatch(pid: job.leaderPID)
        else { return nil }
        self.job = job
        self.watch = watch
    }

    fileprivate func matches(_ current: TerminalForegroundJob?) -> Bool {
        current == job && watch.isCurrent
    }
}

final class TerminalInputTargets: Sendable {
    private struct Pending {
        weak var target: TerminalInputTarget?
    }

    private let pending = Mutex(Pending())
    private let foregroundJob: @Sendable () -> TerminalForegroundJob?
    private let insertingFiles = TaskLocal(wrappedValue: false)

    init(foregroundJob: @escaping @Sendable () -> TerminalForegroundJob?) {
        self.foregroundJob = foregroundJob
    }

    // OSC 52 preparation and user input can run under SwiftTerm's terminal lock.
    // Read only the independent process snapshot here. Calling the view would reenter it.
    func snapshot() -> TerminalInputTarget? {
        let job = foregroundJob()
        return pending.withLock { state in
            if let target = state.target, target.matches(job) { return target }
            let target = job.flatMap(TerminalInputTarget.init)
            state.target = target
            return target
        }
    }

    // SwiftTerm reports our own file paste synchronously as user input. Inserting
    // these quoted paths must not cancel another drop pending on the same shell.
    @MainActor
    func insertFiles(_ paste: () -> Void) {
        insertingFiles.withValue(true, operation: paste)
    }

    func invalidate() {
        guard !insertingFiles.get() else { return }
        pending.withLock { $0.target = nil }
    }
}
