// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Darwin
import Foundation

enum LoginAccount {
    static func launchPlan() -> ShellLaunchPlan {
        #if MOON_RABBIT_ACCESSIBILITY_TESTS
            return accessibilityFixture
        #else
            let plan = launchPlan(
                shell: configuredShell(),
                homeDirectory: FileManager.default.homeDirectoryForCurrentUser.path)
            return plan.enablingHistory(
                .bundled(), zshDirectory: ProcessInfo.processInfo.environment["ZDOTDIR"])
        #endif
    }

    #if MOON_RABBIT_ACCESSIBILITY_TESTS
        private static var accessibilityFixture: ShellLaunchPlan {
            let script = #"""
                printf '\033]0;Accessibility fixture\007fixture ready\nreview target 314159\n'
                while IFS= read -r command; do
                    case "$command" in
                        scrollback)
                            printf 'scrollback target 271828\n'
                            for i in {1..100}; do printf 'fixture line %s\n' "$i"; done ;;
                        blocked) printf '\033]7501;state=blocked\007\ninput requested\n' ;;
                        idle) printf '\033]7501;state=idle\007\ninput acknowledged\n' ;;
                        *) printf 'fixture received %s\n' "$command" ;;
                    esac
                done
                """#
            return ShellLaunchPlan(
                executable: "/bin/zsh", arguments: ["-f", "-c", script], argumentZero: "zsh",
                directory: FileManager.default.temporaryDirectory.path)
        }
    #endif

    static func launchPlan(shell: String?, homeDirectory: String) -> ShellLaunchPlan {
        ShellLaunchPlan.login(shell: executableShell(shell), homeDirectory: homeDirectory)
    }

    private static func executableShell(_ shell: String?) -> String? {
        guard let shell, shell.hasPrefix("/") else { return nil }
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
