// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismFindResumesTheSelectedMatchAfterResize() async throws {
        let line = "go " + String(repeating: "x", count: 18) + " go go"
        let app = try HostedCommandWindow(.prompt("'\(line)'")).scoped()
        let view = app.controller.terminal
        try await view.expectVisibleLine(line)
        let field = try openFindField(in: view, app: app)
        let editor = try #require(field.currentEditor())
        try replaceFindQuery("go", in: field)
        try await view.waitForFind()
        try #require(view.selectedRange() == NSRange(0..<2))
        try view.resizeFind(columns: 32)
        try #require(view.selectedRange() == NSRange(0..<2))
        try app.key(.return, in: editor)
        try #require(view.selectedRange() == NSRange(22..<24))
        try view.resizeFind(columns: 18)
        try #require(view.selectedRange() == NSRange(23..<25))
        try app.key(.return, in: editor)
        #expect(view.accessibilitySelectedTextRange() == NSRange(25..<27))
        try chooseFindItem("Find Previous", in: field)
        #expect(view.accessibilitySelectedTextRange() == NSRange(22..<24))
        try view.checkReplacedMatch(in: app, editor: editor)
        #expect(app.window.firstResponder === editor && view.session.inputRevision == 0)
    }
}

extension PrismTerminalView {
    fileprivate func resizeFind(columns: Int) throws {
        let cell = gridCellSize
        setFrameSize(NSSize(width: (CGFloat(columns) + 0.5) * cell.width, height: cell.height * 8))
        try #require(session.machine.columns == columns)
    }

    fileprivate func checkReplacedMatch(in app: HostedCommandWindow, editor: NSView) throws {
        // An unrelated repaint followed by a manual selection in the same
        // physical range must not revive the previous Find occurrence.
        feed(text: "\u{1b}[Hgo " + String(repeating: "y", count: 18) + " go go")
        select(23..<25)
        try resizeFind(columns: 32)
        try #require(selectedPlainText == "go")
        try app.key(.return, in: editor)
        #expect(selectedRange() == NSRange(0..<2))
    }
}
