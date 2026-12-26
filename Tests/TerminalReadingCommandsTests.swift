// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func onlyTrialMenusOfferEngineActivityAndKeptText() throws {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        for enabled in [false, true] {
            let delegate = TerminalApplicationDelegate(
                launchPlan: shellFixture("exit 0"), defaults: defaults, makeSession: startupSession)
            delegate.copyActivity = enabled ? TerminalCopyActivity(defaults: defaults) : nil
            let menu = delegate.makeMenu(windowMenu: delegate.makeWindowMenu())
            let application = try #require(menu.items.first?.submenu)
            let edit = try #require(menu.item(withTitle: "Edit")?.submenu)
            #expect((application.item(withTitle: "Engine Activity…") != nil) == enabled)
            #expect((edit.item(withTitle: "Keep Visible Text") != nil) == enabled)
            #expect((edit.item(withTitle: "Keep Selection") != nil) == enabled)
            for name in [
                "Share Selection…", "Ask About Selection…", "Insert Shared Selection",
                "Reveal Evidence", "Switch Between Terminal and Agent",
            ] {
                #expect((edit.item(withTitle: name) != nil) == enabled)
            }
        }
    }
}

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    extension TerminalWindowTests {
        @Test
        func keptTextOutlivesOutputExitAndTheOriginalPane() async throws {
            let fixture = ReadingFixture()
            defer { fixture.close() }
            let terminal = try await fixture.ready()
            let captured = fixture.board.changeCount
            let reader = try fixture.keep()
            #expect(reader.reading.textView.string == "visible 界")
            #expect(fixture.board.changeCount == captured)
            terminal.terminal.send(txt: "next\n")
            try await waitFor("the first and only input to reach the shell") {
                !terminal.isRunning && terminal.terminal.accessibilityValue() as? String == "done"
            }
            let final = try fixture.keep()
            #expect(final.reading.textView.string == "done")
            terminal.view.window?.close()
            #expect(terminal.isClosed && fixture.app.delegate.readers.windows.count == 2)
            #expect(terminal.captureReading(.viewport, byteLimit: 1024) == .unavailable)
            #expect(reader.reading.textView.accessibilityValue() == "visible 界")
            reader.close()
            #expect(fixture.app.delegate.readers.windows == [final])
            fixture.focus(final)
            #expect(fixture.app.delegate.copyActivityWindow === final)
            fixture.app.delegate.closeFromMenu(nil)
            #expect(fixture.app.delegate.readers.windows.isEmpty)
            #expect(fixture.activity.runtime.events.map(\.outcome) == [.retained, .retained])
        }

        @Test
        func keptTextOwnsFindWithoutTargetingTheLivePane() async throws {
            let fixture = ReadingFixture()
            defer { fixture.close() }
            let terminal = try await fixture.ready()
            let before = fixture.app.findPasteboard.changeCount
            let reader = try fixture.keep()
            fixture.focus(reader)
            #expect(fixture.app.delegate.activeController == nil)
            let menu = try #require(fixture.edit.item(withTitle: "Find")?.submenu)
            let use = try #require(menu.item(withTitle: "Use Selection for Find"))
            let next = try #require(menu.item(withTitle: "Find Next"))
            menu.update()
            #expect(!use.isEnabled && next.isEnabled)
            reader.reading.textView.setSelectedRange(NSRange(location: 8, length: 1))
            menu.update()
            try #require(use.isEnabled)
            menu.performActionForItem(at: menu.index(of: use))
            #expect(reader.reading.searchField.stringValue == "界")
            menu.performActionForItem(at: menu.index(of: next))
            #expect(reader.firstResponder === reader.reading.textView)
            #expect(terminal.view.window?.firstResponder === terminal.view)
            #expect(fixture.app.findPasteboard.changeCount == before)
            #expect(fixture.activity.runtime.events.map(\.outcome) == [.retained, .found])
        }

        @Test
        func viewportBoundIsExactAndAStaleRequestCannotFallThrough() async throws {
            let fixture = ReadingFixture()
            defer { fixture.close() }
            let session = try await fixture.ready()
            let count = "visible 界".utf8.count
            #expect(session.captureReading(.viewport, byteLimit: count) == .retained("visible 界"))
            #expect(session.captureReading(.viewport, byteLimit: count - 1) == .exceedsLimit)
            let item = try #require(fixture.edit.item(withTitle: "Keep Visible Text"))
            fixture.edit.update()
            try #require(item.isEnabled)
            #expect(fixture.activity.runtime.events.isEmpty)
            try #require(session.view.window?.makeFirstResponder(nil) == true)
            fixture.app.delegate.keepVisibleText(item)
            #expect(fixture.activity.runtime.events.map(\.outcome) == [.staleTarget])
            #expect(fixture.app.delegate.readers.windows.isEmpty)
            fixture.edit.update()
            #expect(!item.isEnabled)
            fixture.activity.isPaused = true
            try #require(session.view.window?.makeFirstResponder(session.view) == true)
            let reader = try fixture.keep()
            #expect(reader.reading.textView.string == "visible 界")
            #expect(fixture.activity.runtime.events.map(\.outcome) == [.staleTarget])
        }
    }

    @MainActor
    struct ReadingFixture {
        let suite = UUID().uuidString
        let defaults: UserDefaults
        let activity: TerminalCopyActivity
        let app: AppFixture
        let board = NSPasteboard.withUniqueName()
        var edit: NSMenu { app.application.mainMenu?.item(withTitle: "Edit")?.submenu ?? NSMenu() }

        init() {
            let plan = shellFixture(
                #"""
                /bin/stty raw -echo || exit 1
                printf 'visible 界'
                IFS= read -r reply && [ "$reply" = next ] || exit 2
                printf '\033[2J\033[Hdone'
                """#)
            defaults = AppFixture.isolatedDefaults(suiteName: suite)
            activity = TerminalCopyActivity(defaults: defaults, pasteboard: board)
            let find = NSPasteboard.withUniqueName()
            let delegate = TerminalApplicationDelegate(
                launchPlan: plan, defaults: AppFixture.isolatedDefaults()
            ) { [board, activity] frame in
                let session = SwiftTermSession(frame: frame, clipboardPasteboard: board)
                session.terminal.findPasteboard = find
                session.terminal.copyActivity = activity
                return session
            }
            delegate.copyActivity = activity
            app = AppFixture(unlaunched: delegate, findPasteboard: find)
            app.finishLaunching()
        }

        func focus(_ window: NSWindow) {
            let terminal = app.delegate.controllers.first?.window
            app.delegate.windowSelection = {
                TerminalWindowSelection(key: window, main: terminal, ordered: [window])
            }
        }

        func ready() async throws -> SwiftTermSession {
            let controller = try #require(app.delegate.controllers.first)
            let window = try #require(controller.window)
            focus(window)
            let session = try #require(controller.focusedCommandSession as? SwiftTermSession)
            try await waitFor("the fixture’s visible output") {
                session.terminal.accessibilityValue() as? String == "visible 界"
            }
            return session
        }

        func keep(_ title: String = "Keep Visible Text") throws -> TerminalReadingWindow {
            let item = try #require(edit.item(withTitle: title))
            edit.update()
            try #require(item.isEnabled)
            let count = app.delegate.readers.windows.count
            edit.performActionForItem(at: edit.index(of: item))
            try #require(app.delegate.readers.windows.count == count + 1)
            return try #require(app.delegate.readers.windows.last)
        }

        func close() {
            for window in app.delegate.readers.windows { window.close() }
            app.close()
            board.releaseGlobally()
            defaults.removePersistentDomain(forName: suite)
        }
    }
#endif

extension TerminalWindowTests {
    @Test(arguments: [TerminalReadingScope.viewport, .selection])
    func readingFailuresExplainTheDecisionWithoutOpeningAReader(scope: TerminalReadingScope)
        async throws
    {
        let sessions = CompositionSessions()
        let app = AppFixture(shellFixture("exit 0"), makeSession: sessions.make)
        defer { app.close() }
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let activity = TerminalCopyActivity(defaults: defaults)
        app.delegate.copyActivity = activity
        let session = try #require(sessions.created.first)
        let window = try #require(session.view.window)
        app.delegate.windowSelection = {
            TerminalWindowSelection(key: window, main: window, ordered: [window])
        }
        try await exerciseRefusals(scope, session: session, window: window, app: app)
        #expect(app.delegate.readers.windows.isEmpty)
        #expect(session.requestedLimits == [1_048_576, 1_048_576, 1_048_576])
        #expect(
            activity.runtime.events.map(\.outcome)
                == (scope == .selection
                    ? [.emptySelection, .noSelection, .exceedsLimit]
                    : [.emptyViewport, .unavailable, .exceedsLimit]))
    }

    private func exerciseRefusals(
        _ scope: TerminalReadingScope, session: CompositionSession, window: NSWindow,
        app: AppFixture
    ) async throws {
        let missing = scope == .selection ? "no selected text" : "no visible text"
        for result in [TerminalReadingCapture.empty, .unavailable, .exceedsLimit] {
            if scope == .selection {
                session.selectedText = result
                session.viewport = .retained("not selected")
                app.delegate.keepSelection(NSMenuItem())
            } else {
                session.viewport = result
                app.delegate.keepVisibleText(NSMenuItem())
            }
            try await dismissReadingWarning(
                window, message: result == .exceedsLimit ? "exceeds 1 MiB" : missing)
        }
    }

    func dismissReadingWarning(_ window: NSWindow, message expected: String) async throws {
        try await waitFor("the viewport warning to open") {
            window.attachedSheet?.isVisible == true
        }
        let content = try #require(window.attachedSheet?.contentView)
        let message = textValues(in: content).joined(separator: " ")
        #expect(message.contains(expected))
        let ok = try #require(alertButton("OK", in: content))
        ok.performClick(nil)
        try await waitFor("the viewport warning to close") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
    }
}
