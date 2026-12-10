// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Darwin
import Foundation

enum LoginAccount {
    static func launchPlan() -> ShellLaunchPlan {
        let plan = launchPlan(
            shell: configuredShell(),
            homeDirectory: FileManager.default.homeDirectoryForCurrentUser.path)
        return plan.enablingHistory(
            .bundled(), zshDirectory: ProcessInfo.processInfo.environment["ZDOTDIR"])
    }

    static func launchPlan(shell: String?, homeDirectory: String) -> ShellLaunchPlan {
        ShellLaunchPlan.login(shell: executableShell(shell), homeDirectory: homeDirectory)
    }

    private static func executableShell(_ shell: String?) -> String? {
        guard let shell, shell.hasPrefix("/"), !shell.utf8.contains(0) else { return nil }
        var entry = stat()
        guard stat(shell, &entry) == 0, (entry.st_mode & S_IFMT) == S_IFREG,
            access(shell, X_OK) == 0
        else { return nil }
        return shell
    }

    private static func configuredShell() -> String? {
        let capacity = max(16_384, sysconf(_SC_GETPW_R_SIZE_MAX))
        var buffer = [CChar](repeating: 0, count: capacity)
        var entry = passwd()
        var result: UnsafeMutablePointer<passwd>?
        return buffer.withUnsafeMutableBufferPointer { storage in
            let status = getpwuid_r(getuid(), &entry, storage.baseAddress, storage.count, &result)
            guard status == 0, let shell = result?.pointee.pw_shell else { return nil }
            return String(cString: shell)
        }
    }
}
