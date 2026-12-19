// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import Carbon.HIToolbox
    import SwiftTerm
    import Testing

    @testable import MoonRabbit

    @MainActor
    struct CopyMenu {
        let controller: TerminalWindowController
        let window: NSWindow
        private let edit: NSMenu
        private let item: NSMenuItem

        init(_ app: AppFixture, in controller: TerminalWindowController) async throws {
            self.controller = controller
            window = try #require(controller.window)
            edit = try #require(app.application.mainMenu?.item(withTitle: "Edit")?.submenu)
            item = try #require(edit.item(withTitle: "Copy"))
            try #require(item.action == #selector(NSText.copy(_:)))
            try #require(item.keyEquivalent == "c" && item.keyEquivalentModifierMask == .command)
            try await activateTestWindow()
        }

        private func activateTestWindow() async throws {
            // Xcode can start the test host in the background, where nil targets resolve to nil.
            if !NSApp.isActive {
                try #require(ProcessInfo.processInfo.environment["MOON_RABBIT_TEST_HOST"] == "1")
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.addsToRecentItems = false
                configuration.allowsRunningApplicationSubstitution = false
                configuration.promptsUserIfNeeded = false
                configuration.environment = ["MOON_RABBIT_TEST_HOST": "1"]
                let host = try await NSWorkspace.shared.openApplication(
                    at: Bundle.main.bundleURL, configuration: configuration)
                try #require(host.processIdentifier == ProcessInfo.processInfo.processIdentifier)
            }
            window.makeKeyAndOrderFront(nil)
            do {
                try await waitFor("the Copy window to become key on an unlocked desktop") {
                    NSApp.isActive && NSApp.keyWindow === window
                }
            } catch {
                print("Copy test host active: \(NSApp.isActive), window key: \(window.isKeyWindow)")
                throw error
            }
        }

        func validate(for view: NSView) throws {
            edit.update()
            try checkFocus(view)
            try #require(item.isEnabled && item.isAccessibilityEnabled())
        }

        func chooseCopy() {
            edit.performActionForItem(at: edit.index(of: item))
        }

        func pressDisabledCopy(in app: AppFixture) throws {
            edit.update()
            try checkFocus(controller.terminal)
            try #require(!item.isEnabled && !item.isAccessibilityEnabled())
            let key = try app.keyEvent(
                "c", keyCode: UInt16(kVK_ANSI_C), in: window, modifiers: .command)
            app.application.sendEvent(key)
            #expect(window.attachedSheet == nil)
        }

        func switchFocusAfterValidation(from current: NSView, to terminal: LocalProcessTerminalView)
            throws
        {
            try validate(for: current)
            // Change the responder without validating the menu again.
            try #require(window.makeFirstResponder(terminal))
            try checkFocus(terminal)
        }

        func checkFocus(_ view: NSView) throws {
            try #require(window.firstResponder === view && item.target == nil)
            let action = try #require(item.action)
            let target = NSApp.target(forAction: action, to: nil, from: item) as? NSResponder
            try #require(target === view)
            if let terminal = view as? LocalProcessTerminalView {
                try #require(controller.terminal === terminal)
                #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
            }
        }
    }

    @MainActor
    struct CopyRoutingFixture {
        let suite = UUID().uuidString
        let defaults: UserDefaults
        let activity: TerminalCopyActivity
        let app: AppFixture
        let left = NSPasteboard.withUniqueName()
        let right = NSPasteboard.withUniqueName()

        private static var live: ShellLaunchPlan {
            shellFixture(
                #"""
                /bin/stty raw -echo || exit 1
                printf 'pane-%s\r\n' "$$"
                IFS= read -r input || exit 1
                [ "$input" = marker ] || exit 1
                printf 'only marker\r\n'
                """#)
        }

        init(_ plan: ShellLaunchPlan = live) {
            defaults = AppFixture.isolatedDefaults(suiteName: suite)
            activity = TerminalCopyActivity(defaults: defaults)
            var next = left
            app = AppFixture(plan, defaults: defaults) { [right, activity] frame in
                let session = SwiftTermSession(frame: frame, clipboardPasteboard: next)
                next = right
                session.terminal.copyActivity = activity
                return session
            }
        }

        func close() {
            app.close()
            left.releaseGlobally()
            right.releaseGlobally()
            defaults.removePersistentDomain(forName: suite)
        }

        func selectOutput(in terminal: LocalProcessTerminalView, board: NSPasteboard) async throws
            -> String
        {
            let text = "pane-\(terminal.process.shellPid)"
            try await waitFor("the pane’s own shell output") {
                terminal.visibleRowsText(0..<1) == [text]
            }
            try select(text, in: terminal, board: board)
            return text
        }

        func select(_ text: String, in terminal: LocalProcessTerminalView, board: NSPasteboard)
            throws
        {
            try #require(terminal.selectionPasteboard === board)
            try #require(board.setString("sentinel", forType: .string))
            let before = board.changeCount
            terminal.setSelectionRange(
                start: Position(col: 0, row: 0), end: Position(col: text.count, row: 0))
            try #require(terminal.getSelection() == text)
            expectUntouched(board, since: before)
        }

        func expectUntouched(_ board: NSPasteboard, since before: Int) {
            #expect(board.changeCount == before)
            #expect(board.data(forType: .string) == Data("sentinel".utf8))
        }

        func expectCopy(_ text: String, on board: NSPasteboard, since before: Int, accepted: Int) {
            #expect(board.changeCount == before + 1)
            #expect(board.data(forType: .string) == Data(text.utf8))
            expectActivity(accepted: accepted)
        }

        func expectActivity(accepted: Int) {
            for outcome in TerminalCopyActivity.Outcome.allCases {
                #expect(activity.count(outcome) == (outcome == .writeAccepted ? accepted : 0))
            }
        }

        func checkInput(in terminals: [LocalProcessTerminalView]) async throws {
            // With raw input even a stray Control-C becomes part of the child's first line.
            for terminal in terminals { terminal.send(txt: "marker\n") }
            try await waitFor("each child to receive only its marker") {
                terminals.allSatisfy { $0.visibleRowsText(1..<2) == ["only marker"] }
            }
        }
    }
#endif
