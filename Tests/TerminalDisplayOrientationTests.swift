// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [SplitDirection.right, .below])
    func splitFindStaysOperableAcrossPortraitAndLandscape(direction: SplitDirection) async throws {
        let (app, controller) = try AppFixture(orientationInput.shell).openController()
        let first = controller.terminal
        try app.splitPane(direction, in: controller)
        let second = controller.terminal
        try await eventually([first, second].allSatisfy { $0.visibleRowsText(0..<1) == ["go go"] })
        let field = try enterFindQuery("go", in: second, app: app)
        let editor = try #require(field.currentEditor() as? NSTextView)
        try #require(second.accessibilitySelectedTextRange() == NSRange(location: 0, length: 2))
        let portrait = NSSize(width: 320, height: 512)
        let landscape = NSSize(width: portrait.height, height: portrait.width)
        for size in [portrait, landscape, NSSize(width: 512, height: 256), portrait] {
            try fitTerminal(second, to: size)
            try await expectSearchAfterResize(in: second, field: field, editor: editor, app: app)
            #expect(controller.terminal === second)
            #expect(first.accessibilitySelectedText() == nil)
        }
        try app.type(.escape, in: editor)
        try await expectIndependentReplies(active: second, inactive: first, app: app)
    }

    private var orientationInput: FindInput { FindInput(prompt: "go go") }

    private func fitTerminal(_ terminal: NSView, to size: NSSize) throws {
        let window = try #require(terminal.window)
        let screen = NSRect(origin: window.frame.origin, size: size)
        let oversized = screen.insetBy(dx: -100, dy: -100)
        let fitted = try #require(
            TerminalWorkspaceFrame.fit(oversized, in: [screen], minimumSize: window.minSize))
        #expect(fitted == screen)
        window.setFrame(fitted, display: true)
        window.contentView?.layoutSubtreeIfNeeded()
        #expect(window.frame.size == size)
        #expect(window.contentLayoutRect.contains(terminal.convert(terminal.bounds, to: nil)))
    }

    private func expectSearchAfterResize(
        in terminal: PrismTerminalView, field: NSSearchField, editor: NSTextView,
        app: AppFixture
    ) async throws {
        let window = try #require(terminal.window)
        let bar = try activeFindBar(in: terminal)
        try expectFindFits(bar: bar, field: field, in: terminal)
        #expect(field.currentEditor() === editor && window.firstResponder === editor)
        #expect(field.stringValue == "go")
        try await terminal.waitForFind()
        // Resizing can replace the document and clear its native selection.
        // Find should start at the first hit if there is no active match.
        let selected = terminal.accessibilitySelectedTextRange()
        let first = selected == NSRange(location: 0, length: 2)
        for next in first ? [3, 0] : [0, 3] {
            try app.type(.enter, in: editor)
            try await terminal.waitForFind()
            #expect(terminal.accessibilitySelectedText() == "go")
            #expect(
                terminal.accessibilitySelectedTextRange()
                    == NSRange(location: next, length: 2))
            #expect(window.firstResponder === editor)
        }
    }

    private func expectIndependentReplies(
        active: PrismTerminalView, inactive: PrismTerminalView,
        app: AppFixture
    ) async throws {
        let window = try #require(active.window)
        try await expectReply("x", key: kVK_ANSI_X, in: active, app: app)
        #expect(inactive.visibleRowsText(0..<2) == ["go go", ""])
        try app.press(.focusOtherPane, in: window)
        try await expectReply("y", key: kVK_ANSI_Y, in: inactive, app: app)
        #expect(active.visibleRowsText(0..<2) == ["go go", "got <x>"])
        try app.press(.focusOtherPane, in: window)
        try await expectReply("z", key: kVK_ANSI_Z, in: active, row: 2, app: app)
        try await orientationInput.expectLines(["x", "z"], in: active, marker: "a")
        try await orientationInput.expectLines(["y"], in: inactive, marker: "b")
    }

    private func expectReply(
        _ text: String, key: Int, in terminal: PrismTerminalView,
        row: Int = 1, app: AppFixture
    ) async throws {
        let window = try #require(terminal.window)
        #expect(window.firstResponder === terminal)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
        try app.type(text, keyCode: UInt16(key), in: terminal)
        try app.type(.enter, in: terminal)
        let reply = row..<(row + 1)
        try await eventually(terminal.visibleRowsText(reply).first?.hasSuffix(">"), equals: true)
        #expect(terminal.visibleRowsText(reply) == ["got <\(text)>"])
    }
}
