// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import Testing

    @testable import MoonRabbit

    extension TerminalWindowTests {
        @Test
        func prismKeepsScrollbackWithoutClaimingPromptCommands() async throws {
            let app = AppFixture(promptHistory, makeSession: { PrismSession(frame: $0) })
            defer { app.close() }
            let controller = try #require(app.delegate.controllers.first)
            let window = try #require(controller.window)
            let session = try #require(controller.focusedCommandSession as? PrismSession)
            selectMenuSource(window, in: app)
            try await waitFor("the Prism history fixture") {
                session.hasScrollableHistory && session.terminal.string.contains("history-ready")
            }
            let menu = try #require(app.application.mainMenu)
            let edit = try #require(menu.item(withTitle: "Edit")?.submenu)
            edit.update()
            #expect(edit.item(withTitle: "Clear Scrollback")?.isEnabled == true)
            try checkPrismPromptKeys(window, app: app)
            let view = try #require(menu.item(withTitle: "View")?.submenu)
            view.update()
            let live = try #require(view.item(withTitle: "Return to Live"))
            #expect(!live.isEnabled)
            session.terminal.onScroll?(Int.max)
            try #require(session.isScrolledBack)
            try checkPrismPromptKeys(window, app: app)
            try #require(live.isEnabled && live.isAccessibilityEnabled())
            view.performActionForItem(at: view.index(of: live))
            #expect(!session.isScrolledBack && session.terminal.string.contains("history-ready"))
        }

        private func checkPrismPromptKeys(_ window: NSWindow, app: AppFixture) throws {
            let menu = try #require(app.application.mainMenu)
            let view = try #require(menu.item(withTitle: "View")?.submenu)
            view.update()
            let titles = [
                "Previous Prompt", "Next Prompt", "Jump to Last Failed Command",
                "Select Last Command Output",
            ]
            for title in titles {
                let item = try #require(view.item(withTitle: title))
                #expect(!item.isEnabled && !item.isAccessibilityEnabled())
            }
            for (key, code) in [("\u{F700}", 126), ("\u{F701}", 125)] {
                let event = try app.keyEvent(
                    key, keyCode: UInt16(code), in: window, modifiers: .command)
                #expect(!menu.performKeyEquivalent(with: event))
            }
        }

        @Test
        func historyDispatchRechecksCapabilityAfterMenuValidation() throws {
            let sessions = CompositionSessions()
            let app = AppFixture(shellFixture(""), makeSession: sessions.make)
            defer { app.close() }
            let session = try #require(sessions.created.first)
            let window = try #require(session.view.window)
            selectMenuSource(window, in: app)
            let view = try #require(app.application.mainMenu?.item(withTitle: "View")?.submenu)
            view.update()
            let item = try #require(view.item(withTitle: "Previous Prompt"))
            try #require(item.isEnabled)
            session.supportsSemanticHistory = false
            try app.performHistoryItem(item.title)
            #expect(session.historyActions.isEmpty)
            session.supportsSemanticHistory = true
            try app.performHistoryItem(item.title)
            #expect(session.historyActions == [.previousPrompt])
        }
    }
#endif
