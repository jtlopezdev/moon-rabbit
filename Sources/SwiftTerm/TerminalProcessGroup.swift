// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Darwin

import class SwiftTerm.LocalProcess
import enum SwiftTerm.LocalProcessLaunchDirectory

extension TerminalForegroundJob {
    var hasExited: Bool {
        // Signal zero tests group existence without delivering a signal.
        Darwin.kill(-group, 0) == -1 && errno == ESRCH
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

    func directorySample() -> ShellDirectorySample {
        ShellDirectorySample.read(launch: launchDirectory, pid: shellPid, current: Self.directory)
    }

    private static func directory(of pid: pid_t) -> String? {
        // The local shell can change directory even when it doesn't report OSC 7.
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafeBytes(of: info.pvi_cdir.vip_path) { bytes in
            String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8)
        }
    }
}

extension ShellDirectorySample {
    static func read(
        launch: LocalProcessLaunchDirectory?, pid: pid_t, current: (pid_t) -> String?
    ) -> Self {
        // forkpty publishes the child before chdir. Until the child confirms
        // its launch, the kernel can still report this app's own directory.
        switch launch {
        case .pending(let path):
            Self(launch: path, current: nil, hasChild: pid > 0)
        case .ready(let path):
            Self(launch: path, current: pid > 0 ? current(pid) : nil, hasChild: pid > 0)
        case .failed, nil:
            Self(launch: nil, current: nil, hasChild: false)
        }
    }
}
