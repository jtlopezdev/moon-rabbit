// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import Testing

    @testable import MoonRabbit

    extension TerminalWindowTests {
        private var programProbe: ShellLaunchPlan {
            shellFixture(
                #"""
                /bin/stty -echo -icanon min 0 time 20 || exit 1
                expected=$(printf '\033]7501;?\033\\')
                printf '%s' "$expected"
                reply=$(/bin/dd bs=1 count="${#expected}" 2>/dev/null)
                [ "$reply" = "$expected" ] || exit 2
                printf '\033]7501;state=blocked:app=claude-code:kind=question\033\\'
                /bin/stty icanon
                IFS= read -r input
                printf '\033]133;A\007prompt'
                IFS= read -r input
                """#)
        }

        @Test
        func prismAnswersTheAgentAndClearsAttentionAtThePrompt() async throws {
            let app = AppFixture(programProbe, makeSession: { PrismSession(frame: $0) })
            defer { app.close() }
            let controller = try #require(app.delegate.controllers.first)
            let window = try #require(controller.window)
            let view = try #require(controller.terminalView as? PrismTerminalView)
            try await waitFor("child accepted the status probe reply") {
                controller.needsInput && window.tab.accessoryView != nil
            }
            try app.type("\r", keyCode: 36, in: view)
            try await waitFor("new prompt ends the active status") {
                view.string.contains("prompt") && !controller.needsInput
                    && window.tab.accessoryView == nil
            }
        }
    }
#endif
