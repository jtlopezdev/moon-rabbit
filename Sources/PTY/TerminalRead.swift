// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Darwin
import Dispatch

/// A borrowed nonblocking descriptor, used only on the serial output queue.
struct TerminalRead {
    let fd: Int32

    func drain(until deadline: DispatchTime, receive: TerminalProcess.Receive) -> Bool {
        while DispatchTime.now() < deadline {
            if readOnce(receive) != .received { return true }
        }
        return false
    }

    enum Read { case received, idle, ended }

    func readOnce(_ receive: TerminalProcess.Receive) -> Read {
        var bytes = [UInt8](repeating: 0, count: 65_536)
        var count: Int
        repeat { count = read(fd, &bytes, bytes.count) } while count < 0 && errno == EINTR
        if count < 0 && errno == EAGAIN { return .idle }
        guard count > 0 else { return .ended }
        receive(bytes.prefix(count))
        return .received
    }
}
