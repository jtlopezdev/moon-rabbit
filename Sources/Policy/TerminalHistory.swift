// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

enum TerminalHistory {
    static func isFailure(exitStatus: UInt8) -> Bool {
        exitStatus != 0
    }
}
