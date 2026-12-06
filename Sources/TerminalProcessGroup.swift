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
        let readForeground = process.makeForegroundProcessReader()
        let sample = readForeground()
        return sample?.foregroundGroup == shellGroup && sample?.shellPID == shellPID
    }
}

extension LocalProcess {
    func foregroundProcessGroup() -> pid_t? {
        guard case .success(let descriptor?) = duplicatePrimaryDescriptor() else { return nil }
        defer { _ = Darwin.close(descriptor) }
        let group = tcgetpgrp(descriptor)
        return group > 0 ? group : nil
    }
}
