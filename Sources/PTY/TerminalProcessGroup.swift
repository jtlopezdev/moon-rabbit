// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Darwin

extension TerminalProcess {
    func foregroundSample() -> TerminalProcessGroup {
        TerminalProcessGroup(job: foregroundJob(), running: running, pid: shellPid)
    }

    func makeForegroundJobReader() -> @Sendable () -> TerminalForegroundJob? {
        { [weak self] in self?.foregroundJob() }
    }
}

extension TerminalForegroundJob {
    var hasExited: Bool {
        // Signal zero tests group existence without delivering a signal.
        Darwin.kill(-group, 0) == -1 && errno == ESRCH
    }
}

extension ShellDirectorySample {
    static func directory(of pid: pid_t) -> String? {
        // The local shell can change directory even when it doesn't report OSC 7.
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafeBytes(of: info.pvi_cdir.vip_path) { bytes in
            String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8)
        }
    }
}
