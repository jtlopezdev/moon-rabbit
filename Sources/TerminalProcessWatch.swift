// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Darwin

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
