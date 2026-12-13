// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    enum CancelledLinkPress: CaseIterable {
        case leave, dragAway, dragOutAndBack, enterOnRelease
    }

    @Test(arguments: CancelledLinkPress.allCases)
    func cancelledCommandClickLeavesTheLinkAndShellUntouched(_ press: CancelledLinkPress)
        async throws
    {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        var opened: [URL] = []
        let app = AppFixture(fixture.plan) { frame in
            SwiftTermSession(frame: frame, openRelativeFile: { _, url in opened.append(url) })
        }
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        let window = try #require(terminal.window)
        try await waitFor("the shell's relative path") {
            terminal.visibleRowsText(0..<1) == [fixture.displayedLink]
        }
        try cancelLink(press, in: terminal, window: window)
        await drainTerminalCallbacks()
        try #require(window.attachedSheet == nil)
        #expect(window.firstResponder === terminal)
        #expect(opened.isEmpty)
        try clickRelativeLink(in: terminal, window: window)
        try await cancelConfirmation(for: fixture.file, in: window)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
        #expect(opened.isEmpty)
    }

    private func cancelLink(
        _ press: CancelledLinkPress, in terminal: LocalProcessTerminalView, window: NSWindow
    ) throws {
        let link = try relativeLinkPoint(in: terminal)
        let blank = try relativeLinkPoint(in: terminal, row: 2)
        let start = press == .enterOnRelease ? blank : link
        let end = press == .enterOnRelease || press == .dragOutAndBack ? link : blank
        terminal.mouseDown(with: try linkClick(.leftMouseDown, at: start, in: window))
        try #require(window.attachedSheet == nil)
        if press == .dragAway || press == .dragOutAndBack {
            terminal.mouseDragged(with: try linkClick(.leftMouseDragged, at: blank, in: window))
            try #require(window.attachedSheet == nil)
        }
        if press == .dragOutAndBack {
            terminal.mouseDragged(with: try linkClick(.leftMouseDragged, at: link, in: window))
            try #require(window.attachedSheet == nil)
        }
        terminal.mouseUp(with: try linkClick(.leftMouseUp, at: end, in: window))
        #expect(window.attachedSheet == nil)
    }

    private func cancelConfirmation(for file: URL, in window: NSWindow)
        async throws
    {
        try await waitFor("a subsequent click to offer the file") { window.attachedSheet != nil }
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        try await waitFor("the file confirmation to become visible") { sheet.isVisible }
        let content = try #require(sheet.contentView)
        let text = staticTextValues(in: sheet)
        #expect(text.contains("Open this local file?"))
        #expect(text.contains("Resolved using the shell’s current folder."))
        #expect(text.contains(file.path))
        let open = try accessibleAlertButton("Open File", in: content)
        let cancel = try accessibleAlertButton("Cancel", in: content)
        #expect(open.keyEquivalent.isEmpty)
        try #require(sheet.defaultButtonCell?.controlView === cancel)
        cancel.performClick(nil)
        try await waitFor("the default action to cancel the sheet") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
    }
}
