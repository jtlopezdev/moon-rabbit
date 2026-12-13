// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    enum ClipboardConsent: CaseIterable {
        case paste, read

        var message: String {
            self == .paste ? "Paste this text?" : "Let this session read the clipboard?"
        }

        var action: String { self == .paste ? "Paste" : "Allow Once" }
    }

    @Test(arguments: ClipboardConsent.allCases)
    func clipboardConsentCanBeDeclinedWithTheAccessibleDefault(request: ClipboardConsent)
        async throws
    {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        try #require(board.setString("dummy\n", forType: .string))
        let changeCount = board.changeCount
        let app = AppFixture(consentPrompt) {
            SwiftTermSession(
                frame: $0, clipboardPasteboard: board, isClipboardTarget: { _ in true })
        }
        defer { app.close() }
        let pane = try #require(app.delegate.controllers.first?.terminal)
        let window = try #require(pane.window)
        try #require(pane.selectionPasteboard === board)
        try await waitFor("the clipboard prompt") { pane.visibleRowsText(0..<1) == ["ready"] }
        if request == .paste {
            try pasteThroughMenu(in: window, app: app)
        } else {
            pane.send(txt: "query\n")
        }
        try await answerClipboardPrompt(request, allow: false, in: window)
        #expect(window.accessibilityFocusedUIElement as? NSView === pane)
        try await verifyInputAfterCancellation(in: pane, app: app)
        #expect(board.changeCount == changeCount && board.string(forType: .string) == "dummy\n")
    }

    private func verifyInputAfterCancellation(in pane: LocalProcessTerminalView, app: AppFixture)
        async throws
    {
        try app.type("x", keyCode: UInt16(kVK_ANSI_X), in: pane)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: pane)
        try await waitFor("the child to check its input") {
            let result = pane.visibleRowsText(1..<2).first
            return result == "only x" || result == "unexpected input"
        }
        #expect(pane.visibleRowsText(1..<2) == ["only x"])
    }

    // Compare in the child. Echoing an unexpected OSC 52 reply would let
    // the emulator consume it as a clipboard write and hide it from the test.
    private var consentPrompt: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty -echo || exit 1
            printf 'ready\n'
            IFS= read -r reply || exit 1
            if [ "$reply" = query ]; then
                printf '\033]52;p;?\033\\'
                IFS= read -r reply || exit 1
            fi
            if [ "$reply" = x ]; then printf 'only x\n'; else printf 'unexpected input\n'; fi
            IFS= read -r finish
            """#)
    }

    func answerClipboardPrompt(_ request: ClipboardConsent, allow: Bool, in window: NSWindow)
        async throws
    {
        try await waitFor("the consent sheet") { window.attachedSheet?.isVisible == true }
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        let content = try #require(sheet.contentView)
        let text = staticTextValues(in: sheet)
        #expect(text.contains(request.message))
        if !allow { #expect(!text.contains { $0.contains("dummy") }) }
        let action = try accessibleAlertButton(request.action, in: content)
        let cancel = try accessibleAlertButton("Cancel", in: content)
        #expect(action.keyEquivalent.isEmpty)
        try #require(sheet.defaultButtonCell?.controlView === cancel)
        let response = allow ? action : cancel
        response.performClick(nil)
        try await waitFor("the consent sheet to close") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
    }
}
