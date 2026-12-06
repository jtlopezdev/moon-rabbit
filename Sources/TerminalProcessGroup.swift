// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Darwin
import SwiftTerm

extension TerminalForegroundJob {
    var hasExited: Bool {
        // Signal zero tests group existence without delivering a signal.
        Darwin.kill(-group, 0) == -1 && errno == ESRCH
    }

    func shellHasForeground(_ process: LocalProcess) -> Bool {
        let sample = process.foregroundJob()
        return sample?.group == shellGroup && sample?.shellPID == shellPID
    }
}

extension LocalProcess {
    func makeForegroundJobReader() -> @Sendable () -> TerminalForegroundJob? {
        let readForeground = makeForegroundProcessReader()
        return {
            readForeground().map { sample in
                TerminalForegroundJob(
                    shellPID: sample.shellPID, shellGroup: sample.shellGroup,
                    group: sample.foregroundGroup)
            }
        }
    }

    func foregroundJob() -> TerminalForegroundJob? { makeForegroundJobReader()() }
}
