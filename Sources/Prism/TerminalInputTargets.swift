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

    func matches(_ current: TerminalForegroundJob?) -> Bool {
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

    // Sample the process independently before acquiring the pending target lock.
    // Neither the lock nor a live view is needed to check the watched identity.
    func snapshot() -> TerminalInputTarget? {
        let job = foregroundJob()
        return pending.withLock { state in
            if let target = state.target, target.matches(job) { return target }
            let target = job.flatMap(TerminalInputTarget.init)
            state.target = target
            return target
        }
    }

    // Drops share the foreground recipient. Delivering one batch of quoted
    // paths must leave other pending drops for that recipient intact.
    @MainActor
    func insertFiles(_ paste: () -> Void) {
        insertingFiles.withValue(true, operation: paste)
    }

    func invalidate() {
        guard !insertingFiles.get() else { return }
        pending.withLock { $0.target = nil }
    }
}
