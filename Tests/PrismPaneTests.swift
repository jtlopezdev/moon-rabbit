// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import Testing

    @testable import MoonRabbit

    extension TerminalWindowTests {
        @Test
        func prismSplitRechecksTheRecipientBeforeDeliveringInput() async throws {
            let app = AppFixture(splitFixture, makeSession: { PrismSession(frame: $0) })
            defer { app.close() }
            let controller = try #require(app.delegate.controllers.first)
            let window = try #require(controller.window)
            let left = try #require(controller.focusedCommandSession as? PrismSession)
            try await waitFor("first shell") { left.terminal.string.contains("pid:") }
            let prepared = try #require(left.prepareFileInsertion())
            try app.press("d", keyCode: 2, in: window)
            let right = try #require(controller.focusedCommandSession as? PrismSession)
            try #require(left !== right)
            try await waitFor("second shell") { right.terminal.string.contains("pid:") }
            prepared("wrong")
            left.paste("wrong")
            try app.type("r", keyCode: 15, in: right.terminal)
            try app.type("\r", keyCode: 36, in: right.terminal)
            try await waitFor("right child") { right.terminal.string.contains("reply:r:") }
            #expect(!left.terminal.string.contains("reply:"))
            try app.pressFocusPaneShortcut(in: window)
            try app.type("l", keyCode: 37, in: left.terminal)
            try app.type("\r", keyCode: 36, in: left.terminal)
            try await waitFor("left child") { left.terminal.string.contains("reply:l:") }
            #expect(!right.terminal.string.contains("reply:l:"))
        }

        @Test
        func prismReadsSoftWrapsFromTheActivePage() async throws {
            let probe = ShellProbe(makeSession: { PrismSession(frame: $0) })
            defer { probe.session.close() }
            let session = try #require(probe.session as? PrismSession)
            let text = String(repeating: "x", count: session.terminal.columns + 1)
            session.launch(shellFixture("printf '\(text)'"))
            try await probe.waitForEnd()
            #expect(
                session.captureReading(.viewport, byteLimit: text.utf8.count) == .retained(text))
            #expect(session.captureReading(.viewport, byteLimit: 1) == .exceedsLimit)
        }
    }
#endif
