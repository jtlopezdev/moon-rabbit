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

#if MOON_RABBIT_ACCESSIBILITY_TESTS
    import AppKit

    @MainActor
    final class TerminalPanePickerAuditFixture: NSObject, NSApplicationDelegate {
        private let picker = TerminalPanePicker { _ in false }

        static func runIfRequested(in application: NSApplication) -> Bool {
            guard ProcessInfo.processInfo.environment["MOON_RABBIT_AUDIT_PANE_PICKER"] == "1" else {
                return false
            }
            let fixture = Self()
            application.delegate = fixture
            withExtendedLifetime(fixture) { application.run() }
            return true
        }

        func applicationDidFinishLaunching(_ notification: Notification) {
            NSApplication.shared.activate()
            let panes = [
                TerminalPaneChoice(
                    id: UUID(), title: "Agent review", folder: "~/worktrees/review/moon-rabbit",
                    position: "Left pane", status: .needsInput, canReveal: true,
                    question: "Keep the old API field?"),
                TerminalPaneChoice(
                    id: UUID(), title: "Agent review", folder: "~/worktrees/changes/moon-rabbit",
                    position: "Right pane", status: .resultReady, canReveal: true, question: nil),
            ]
            picker.present(panes, from: nil)
            // Keyboard tests cover the field editor. Audit the panel with its editor detached.
            picker.window?.makeFirstResponder(nil)
        }
    }
#endif
