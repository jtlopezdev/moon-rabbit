// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Darwin
import Synchronization

import class SwiftTerm.LocalProcess

// forkpty returns before the child's initial exec. Start observing replacements
// when a launched program produces output, and check for startup execs at close.
final class TerminalLoginShell: Sendable {
    private let executable: String
    private let watch = AtomicLazyReference<TerminalProcessWatch>()

    init(executable: String) {
        let shell = Self.imagePath(executable)
        // macOS /bin/sh launches the interpreter selected by /var/select/sh.
        self.executable = shell == "/bin/sh" ? Self.imagePath("/var/select/sh") : shell
    }

    // Match proc_pidpath, including /private prefixes that Foundation can strip.
    private static func imagePath(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(validatingCString: resolved) ?? path
    }

    func observeOutput(readJob: @Sendable () -> TerminalForegroundJob?) {
        guard watch.load() == nil, let job = readJob(), hasLaunched(pid: job.shellPID),
            let initial = TerminalProcessWatch(pid: job.shellPID)
        else { return }
        _ = watch.storeIfNil(initial)
    }

    private func hasLaunched(pid: Int32) -> Bool {
        guard let image = Self.image(of: pid) else { return false }
        if image == executable { return true }
        // Echo can precede the initial exec or come from the macOS sh launcher.
        // A startup file may already have launched a different program. Watch it too.
        return image != "/bin/sh" && image != Self.image(of: getpid())
    }

    func wasReplaced(pid: Int32) -> Bool {
        Self.image(of: pid) != executable || watch.load()?.isCurrent == false
    }

    private static func image(of pid: Int32) -> String? {
        // Swift doesn't import the expression macro PROC_PIDPATHINFO_MAXSIZE.
        var path = [UInt8](repeating: 0, count: Int(4 * MAXPATHLEN))
        let size = proc_pidpath(pid, &path, UInt32(path.count))
        guard size > 0 else { return nil }
        return String(decoding: path.prefix(Int(size)), as: UTF8.self)
    }
}

extension LocalProcess {
    func foregroundSample() -> (activity: TerminalForeground, job: TerminalForegroundJob?) {
        let job = foregroundJob()
        guard running else { return (.inactive, nil) }
        guard let job, shellPid == job.shellPID else { return (.unknown, nil) }
        let activity = TerminalClosePolicy.foreground(
            shellGroup: job.shellGroup, terminalGroup: job.group)
        return (activity, job)
    }

    func closeActivity(login: TerminalLoginShell?) -> TerminalCloseActivity {
        let sample = foregroundSample()
        guard let job = sample.job else {
            return TerminalCloseActivity(foreground: sample.activity)
        }
        guard let stopped = stoppedChildGroups(of: job.shellPID) else {
            return TerminalCloseActivity(foreground: .unknown, job: job)
        }
        return TerminalCloseActivity(
            foreground: sample.activity, job: job,
            shellReplaced: login?.wasReplaced(pid: job.shellPID) == true, stoppedGroups: stopped)
    }
}

// Job control returns the terminal to the shell on Ctrl-Z. Only sample its
// immediate children at close time. A full buffer means the view is incomplete.
private func stoppedChildGroups(of shell: pid_t) -> Set<Int32>? {
    var children = [pid_t](repeating: 0, count: 256)
    let capacity = Int32(children.count * MemoryLayout<pid_t>.stride)
    let count = proc_listchildpids(shell, &children, capacity)
    guard count >= 0 && count < children.count else { return nil }
    var groups = Set<Int32>()
    for child in children.prefix(Int(count)) {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(child, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else {
            if errno == ESRCH { continue }
            return nil
        }
        if info.pbsi_ppid == shell && info.pbsi_status == SSTOP {
            groups.insert(Int32(info.pbsi_pgid))
        }
    }
    return groups
}
