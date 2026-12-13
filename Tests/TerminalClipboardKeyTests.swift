// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [true, false])
    func escapeCancelsOnlyTheAddressedClipboardPrompt(newestFirst: Bool) async throws {
        let app = AppFixture(shellFixture("printf 'ready\\n'; IFS= read -r reply")) {
            SwiftTermSession(frame: $0, isClipboardTarget: { _ in true })
        }
        defer { app.close() }
        app.delegate.newWindow(nil)
        let controllers = app.delegate.controllers
        try #require(controllers.count == 2)
        let first = try await showPastePrompt(in: controllers[0])
        let second = try await showPastePrompt(in: controllers[1])
        let (target, other) = newestFirst ? (second, first) : (first, second)
        try app.sendEscape(to: target.sheet)
        try await waitFor("the selected prompt to close") { target.window.attachedSheet == nil }
        try #require(other.window.attachedSheet === other.sheet)
        try app.sendEscape(to: other.sheet)
        try await waitFor("the remaining prompt to close") { other.window.attachedSheet == nil }
    }

    private func showPastePrompt(in controller: TerminalWindowController) async throws
        -> (window: NSWindow, sheet: NSWindow)
    {
        let window = try #require(controller.window)
        try await waitFor("the waiting shell") {
            controller.terminal.visibleRowsText(0..<1) == ["ready"]
        }
        controller.terminal.pasteText("discard\n")
        return (window, try #require(window.attachedSheet))
    }
}
