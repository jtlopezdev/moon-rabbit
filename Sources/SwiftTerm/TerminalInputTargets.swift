// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Darwin
import Synchronization

// An exec can replace even the same executable without changing the foreground group.
final class TerminalProcessWatch: Sendable {
    private let queue: Int32

    init?(pid: Int32) {
        let queue = kqueue()
        guard queue >= 0 else { return nil }
        var event = kevent64_s()
        event.ident = UInt64(pid)
        event.filter = Int16(EVFILT_PROC)
        event.flags = UInt16(EV_ADD | EV_ONESHOT)
        event.fflags = UInt32(NOTE_EXEC) | UInt32(NOTE_EXIT)
        guard kevent64(queue, &event, 1, nil, 0, UInt32(KEVENT_FLAG_IMMEDIATE), nil) == 0 else {
            close(queue)
            return nil
        }
        self.queue = queue
    }

    deinit { close(queue) }

    var isCurrent: Bool {
        // Poll without consuming the event, so repeated checks cannot restore approval.
        var descriptor = pollfd(fd: queue, events: Int16(POLLIN), revents: 0)
        return poll(&descriptor, 1, 0) == 0
    }
}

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
