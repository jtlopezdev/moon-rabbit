// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct TerminalForegroundJob: Hashable, Sendable {
    let shellPID: Int32
    let shellGroup: Int32
    let group: Int32

    var isShell: Bool { group == shellGroup }

    // The shell can share a group led by a different process.
    var leaderPID: Int32 { isShell ? shellPID : group }
}
