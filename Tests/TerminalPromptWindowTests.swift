// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func promptShortcutCannotScrollAnotherWindow() async throws {
        let app = AppFixture(promptHistory)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first?.terminal)
        let firstWindow = try #require(first.window)
        try app.press("n", keyCode: 45, in: firstWindow)
        let second = try #require(app.delegate.controllers.last?.terminal)
        let secondWindow = try #require(second.window)
        app.delegate.windowSelection = {
            TerminalWindowSelection(key: secondWindow, main: secondWindow, ordered: [secondWindow])
        }
        try await waitForPromptHistory(in: first)
        try await waitForPromptHistory(in: second)
        let firstTop = first.visibleRowsText(0..<1)
        let secondTop = second.visibleRowsText(0..<1)

        try app.type("\u{F700}", keyCode: 126, in: first, modifiers: .command)
        #expect(first.visibleRowsText(0..<1) == firstTop)
        #expect(second.visibleRowsText(0..<1) == secondTop)

        try app.type("\u{F700}", keyCode: 126, in: second, modifiers: .command)
        #expect(second.visibleRowsText(0..<1) == ["second-prompt> command"])
    }
}
