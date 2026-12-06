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

    func shellDirectory() -> String? {
        // The local shell can change directory even when it doesn't report OSC 7.
        let pid = shellPid
        guard pid > 0 else { return nil }
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafeBytes(of: info.pvi_cdir.vip_path) { bytes in
            String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8)
        }
    }
}
