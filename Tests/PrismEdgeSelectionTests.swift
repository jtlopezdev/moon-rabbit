// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func heldEdgeSelectionKeepsVisibleHistoryAccessibleUntilCopy() async throws {
        let script = "/usr/bin/jot -w 'row %d 界' 200; printf 'ready'; IFS= read -r line"
        let fixture = try PrismDragFixture().scoped()
        let view = fixture.view
        let app = fixture.installMenuAndLaunch(shellFixture(script))
        try await eventually(view.accessibleOutput?.hasSuffix("ready") == true)
        let anchor = fixture.top + 3
        var top = fixture.top
        let start = fixture.point(column: 4, row: 3)
        try fixture.window.drag(view, from: start, to: fixture.point(column: 0, row: 0)) { _ in
            for _ in 0..<2 {
                fixture.waitForScroll(before: top)
                #expect(fixture.top < top)
                top = fixture.top
                fixture.expectRows(top..<anchor)
            }
        }
        #expect(fixture.window.firstResponder === view)
        let expected = fixture.expectRows(top..<anchor)
        try app.expectFreshCopy(expected, in: fixture.window, board: fixture.board)
        view.advanceSelection()
        await drainTerminalCallbacks()
        #expect(fixture.top == top)
        #expect(view.selectedPlainText == expected)
        fixture.expectBoard(expected, writes: 1)
    }

    @Test(arguments: [false, true])
    func heldEdgeStepsStopAtBothBounds(down: Bool) throws {
        let fixture = try PrismDragFixture().scoped()
        let view = fixture.view
        fixture.session.launch(.waitingForInput)
        let lines = (1...80).map { "row \($0) 界" }
        view.feed(text: lines.joined(separator: "\r\n"))
        if down { fixture.session.scroll(by: .max) }
        let initial = fixture.top
        let anchor = initial + 3
        let start = fixture.point(column: 4, row: 3)
        let end = fixture.point(column: 0, row: down ? view.rows - 1 : 0)
        let distance = fixture.session.machine.historyCount
        try fixture.window.drag(view, from: start, to: end) { _ in
            for step in 1...(distance + 1) {
                view.advanceSelection()
                #expect(fixture.top == initial + (down ? 1 : -1) * min(step, distance))
            }
        }
        let expected =
            down
            ? String(lines[(anchor - 1)..<79].joined(separator: "\n").dropFirst(4)) + "\n"
            : lines.prefix(anchor - 1).joined(separator: "\n") + "\nrow "
        #expect(view.selectedPlainText == expected)
        fixture.expectBoard()
    }
}

extension TerminalWindowTests {
    enum AnchorEdit: CaseIterable { case rendered, beforeTick, beforeRelease }

    @Test(arguments: AnchorEdit.allCases)
    func offscreenAnchorEditsRetireEdgeSelection(timing: AnchorEdit) throws {
        let fixture = try PrismDragFixture().scoped()
        let view = fixture.view
        fixture.session.launch(.waitingForInput)
        view.feed(text: (1...80).map { "row \($0) 界" }.joined(separator: "\r\n"))
        let start = fixture.point(column: 4, row: view.rows - 2)
        try fixture.window.drag(view, from: start, to: fixture.point(column: 0, row: 0)) { _ in
            view.advanceSelection()
            view.advanceSelection()
            let top = fixture.top
            #expect(view.selectedPlainText?.hasSuffix("row ") == true)
            // The original anchor is now just below the viewport. Change
            // only that row, leaving every visible character intact.
            let edit = "\u{1b}[\(view.rows - 1);1H!"
            fixture.session.dataReceived(slice: Array(edit.utf8)[...])
            if timing == .beforeRelease { return }
            if timing == .rendered { fixture.session.render() }
            view.advanceSelection()
            #expect(fixture.top == top)
            #expect(view.accessibilitySelectedText() == nil)
        }
        #expect(view.selectedPlainText == nil)
        view.copy(nil)
        fixture.expectBoard()
    }

    @Test
    func shiftEdgeDragExtendsTheExistingSelection() throws {
        let fixture = try PrismDragFixture().scoped()
        let view = fixture.view
        fixture.session.launch(.waitingForInput)
        view.feed(text: (1...80).map { "row \($0) 界" }.joined(separator: "\r\n"))
        let initial = fixture.top
        let row = (view.string as NSString).range(of: "row \(initial + 4) 界")
        try #require(row.location != NSNotFound)
        view.setSelectedRange(NSRange(location: row.location, length: 4))
        try fixture.window.drag(
            view, from: fixture.point(column: 0, row: 2), to: fixture.point(column: 0, row: 0),
            modifiers: [.shift]
        ) { _ in
            view.advanceSelection()
            #expect(fixture.top == initial - 1)
        }
        fixture.expectRows((initial - 1)..<(initial + 4))
    }
}

extension PrismDragFixture {
    fileprivate var top: Int { session.machine.document.viewport.lowerBound + 1 }

    fileprivate func point(column: Int, row: Int) -> NSPoint {
        let cell = view.gridCellSize
        return NSPoint(x: CGFloat(column) * cell.width + 1, y: (CGFloat(row) + 0.5) * cell.height)
    }

    fileprivate func waitForScroll(before row: Int) {
        let deadline = ContinuousClock.now + .seconds(3)
        // One drag event has already been consumed. Let the tracking-mode
        // timer run with the pointer held still until a new frame arrives.
        while top == row && ContinuousClock.now < deadline {
            RunLoop.current.run(mode: .eventTracking, before: Date(timeIntervalSinceNow: 0.01))
        }
    }

    @discardableResult
    fileprivate func expectRows(_ range: Range<Int>) -> String {
        let text = range.map { "row \($0) 界\n" }.joined() + "row "
        let selected = NSRange(location: 0, length: text.utf16.count)
        #expect(view.visibleRowsText(0..<1) == ["row \(range.lowerBound) 界"])
        #expect(view.selectedPlainText == text)
        #expect(view.accessibilitySelectedText() == text)
        #expect(view.accessibilitySelectedTextRange() == selected)
        #expect(view.accessibilityString(for: selected) == text)
        expectBoard()
        return text
    }
}

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func heldEdgeCancellationRetiresTheNextTick(pendingOutput: Bool) throws {
        let fixture = try PrismDragFixture().scoped()
        let view = fixture.view
        fixture.session.launch(.waitingForInput)
        view.feed(text: (1...80).map { "row \($0) 界" }.joined(separator: "\r\n"))
        let start = fixture.point(column: 4, row: 3)
        try fixture.window.drag(view, from: start, to: fixture.point(column: 0, row: 0)) { _ in
            view.advanceSelection()
            #expect(fixture.session.machine.scrolledBack == 1)
            if pendingOutput {
                fixture.session.dataReceived(slice: Array("\u{1b}[2J".utf8)[...])
            } else {
                view.cancelOperation(nil)
            }
            view.advanceSelection()
            #expect(view.accessibilitySelectedText() == nil)
            view.copy(nil)
        }
        view.advanceSelection()
        #expect(fixture.session.machine.scrolledBack == 1)
        #expect(view.selectedPlainText == nil)
        fixture.expectBoard()
    }

    @Test
    func historicalSelectionSurvivesLaterOutputUntilHistoryIsCleared() throws {
        let fixture = try PrismDragFixture().scoped()
        let view = fixture.view
        let session = fixture.session
        session.launch(.waitingForInput)
        view.feed(text: (1...80).map { "row \($0) 界" }.joined(separator: "\r\n"))
        session.scroll(by: .max)
        try fixture.window.drag(
            view, from: fixture.point(column: 0, row: 1), to: fixture.point(column: 5, row: 1))
        try #require(view.selectedPlainText == "row 2")
        session.performHistoryAction(.returnToLive)
        view.feed(text: "\r\nrow 81 界")
        #expect(view.selectedRange().length == 0 && session.hasTextSelection)
        #expect(session.captureReading(.selection, byteLimit: 5) == .retained("row 2"))
        #expect(view.accessibilitySelectedText() == "row 2")
        let copy = NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        #expect(view.validateUserInterfaceItem(copy))
        session.clearScrollback()
        #expect(view.accessibilitySelectedText() == nil)
        #expect(!session.hasTextSelection && !view.validateUserInterfaceItem(copy))
        view.copy(nil)
        fixture.expectBoard()
    }
}
