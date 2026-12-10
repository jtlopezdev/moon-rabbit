// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

func startupLaunchPlan() -> ShellLaunchPlan {
    #if MOON_RABBIT_ACCESSIBILITY_TESTS
        if let script = ProcessInfo.processInfo.environment["MOON_RABBIT_ACCESSIBILITY_SCRIPT"] {
            return ShellLaunchPlan(
                executable: "/bin/zsh", arguments: ["-f", "-c", script], argumentZero: "zsh",
                directory: FileManager.default.temporaryDirectory.path)
        }
    #endif
    return LoginAccount.launchPlan()
}
