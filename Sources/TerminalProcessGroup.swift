import Darwin
import SwiftTerm

struct TerminalForegroundJob: Hashable {
    let shellPID: pid_t
    let shellGroup: pid_t
    let group: pid_t

    var hasExited: Bool {
        // Signal zero tests group existence without delivering a signal.
        Darwin.kill(-group, 0) == -1 && errno == ESRCH
    }

    func shellHasForeground(_ process: LocalProcess) -> Bool {
        process.foregroundProcessGroup() == shellGroup && process.shellPid == shellPID
    }
}

extension LocalProcess {
    func foregroundProcessGroup() -> pid_t? {
        guard case .success(let descriptor?) = duplicatePrimaryDescriptor() else { return nil }
        defer { _ = Darwin.close(descriptor) }
        let group = tcgetpgrp(descriptor)
        return group > 0 ? group : nil
    }

    func foregroundJob() -> TerminalForegroundJob? {
        let shell = shellPid
        guard shell > 0 else { return nil }
        let shellGroup = getpgid(shell)
        guard shellGroup > 0, let group = foregroundProcessGroup(), group != shellGroup,
            shellPid == shell
        else { return nil }
        return TerminalForegroundJob(shellPID: shell, shellGroup: shellGroup, group: group)
    }
}
