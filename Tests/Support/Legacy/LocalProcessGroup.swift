// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Darwin
import SwiftTerm

@testable import MoonRabbit

extension LocalProcess {
    func foregroundSample() -> TerminalProcessGroup {
        TerminalProcessGroup(job: foregroundJob(), running: running, pid: shellPid)
    }

    func closeActivity(login: TerminalLoginShell?) -> TerminalCloseActivity {
        foregroundSample().closeActivity(login: login)
    }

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
        ShellDirectorySample.read(
            launch: launchDirectory, pid: shellPid, current: ShellDirectorySample.directory)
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
