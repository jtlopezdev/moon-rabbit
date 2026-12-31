// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [true, false])
    func commandClickRestoresThePaneThatWasTyping(fromShell: Bool) async throws {
        let (split, reader, id) = try await collapsedCitation()
        try await split.recipient.presentUpdate("\u{1b}[2J\u{1b}[H[\(id):1–2] Missing fact?")
        let origin = fromShell ? split.source : split.destination
        try #require(split.window.makeFirstResponder(origin))
        split.recipient.receiveFrames("\r\nWorking 2")
        try #require(split.recipient.liveRevision != split.destination.displayedRevision)
        try split.clickCitation()
        try #require(split.window.firstResponder === reader.textView)
        try #require(reader.textView.accessibilitySelectedText() == SharingSplit.selected)
        try split.checkUndisclosed()
        try split.escape(reader.textView, to: origin)
        try split.checkUndisclosed()
        try await split.verifyTyping(origin: origin)
    }

    enum ReplacedReference: CaseIterable { case changed, shifted, erased }

    @Test(arguments: ReplacedReference.allCases)
    func aPendingFrameCannotRedirectACommandClick(replacement: ReplacedReference) async throws {
        let (fixture, session, view, reader, id) = try await SelectionFixture().shareSelection()
        let before = fixture.board.changeCount
        let next =
            switch replacement {
            case .changed: "[\(id):1]"
            case .shifted: " [\(id):2]"
            case .erased: "Working"
            }
        try await session.presentUpdate("\u{1b}[2J\u{1b}[H[\(id):2] ready")
        session.receiveFrames("\r\u{1b}[K\(next)")
        try #require(session.liveRevision != view.displayedRevision)
        try #require(!session.links.follow(at: 3))
        try #require(!reader.hasTextSelection && view.window?.firstResponder === view)
        try await eventually(session.liveRevision, equals: view.displayedRevision)
        #expect(!reader.hasTextSelection && session.process.sendCount == 0)
        #expect(
            fixture.board.changeCount == before && fixture.app.delegate.readers.drafts == [reader])
    }

    @Test(arguments: [true, false], [true, false])
    func anIncompleteRangeKeepsTheTypingPaneUntilExplicitlySelected(enclosed: Bool, tail: Bool)
        async throws
    {
        let (split, reader, id) = try await collapsedCitation()
        let word = enclosed ? "(\(id):1-\r\n  2)." : "\(id):1-\r\n  2"
        try await split.recipient.presentUpdate("\u{1b}[2J\u{1b}[H\(word)\r\nWaiting")
        let shell = split.source
        try #require(split.window.makeFirstResponder(shell))
        let rect = try visibleText(tail ? "  2" : id, in: split.destination)
        try split.clickCitation(at: NSPoint(x: rect.maxX - 6, y: rect.midY))
        try #require(split.window.firstResponder === shell)
        try #require(split.panel?.mode == .collapsed)
        try split.checkUndisclosed()
        try await split.verifyTyping(origin: shell)
        try split.followCompleteRange(word, reader: reader)
        try await verifyPastedBytes(Data(), at: split.bytes)
    }

    enum PrintedPair: CaseIterable {
        case left, invalidRight, right, invalidLeft, replaced, timer
        var first: Bool { self != .right && self != .invalidLeft }
        var pending: Bool { self == .replaced || self == .timer }
        var valid: Bool { self == .left || self == .right || self == .timer }
    }

    @Test(arguments: PrintedPair.allCases)
    func commandClickChecksBothPrintedTargets(_ pair: PrintedPair) async throws {
        let (split, reader, id) = try await collapsedCitation()
        let left = id + (pair == .invalidLeft ? ":0" : ":1")
        let right = id + (pair == .invalidRight ? ":1-3" : ":1-2")
        let prefix = pair.pending ? "" : "  "
        try await split.recipient.presentUpdate("\u{1b}[2J\u{1b}[H\(prefix)(\(left), \(right)).")
        let shell = split.source
        try #require(split.window.makeFirstResponder(shell))
        if pair.pending {
            let next = pair == .replaced ? "\r\u{1b}[K(\(left), \(id):2)." : "\r\nWorking 2"
            split.recipient.receiveFrames(next)
            try #require(split.recipient.liveRevision != split.destination.displayedRevision)
            try split.clickCitation()
        } else {
            let point = try visibleText(pair.first ? left : right, in: split.destination)
            try split.clickCitation(at: NSPoint(x: point.midX, y: point.midY))
        }
        try checkPrintedPair(pair, in: split, reader: reader)
        try split.checkUndisclosed()
        try await split.verifyTyping(origin: shell)
    }

    private func checkPrintedPair(
        _ pair: PrintedPair, in split: SharingSplit, reader: TerminalReading
    ) throws {
        let text = reader.textView
        if pair.valid {
            try #require(split.window.firstResponder === text)
            let saved = pair.first ? "cache miss" : SharingSplit.selected
            #expect(text.accessibilitySelectedText() == saved)
            try split.app.type(.escape, in: text)
        }
        try #require(split.window.firstResponder === split.source)
        try #require(split.panel?.mode == .collapsed)
    }
}

extension SharingSplit {
    func clickCitation(at position: NSPoint = NSPoint(x: 25, y: 8)) throws {
        let pane = destination
        let host = window
        host.contentView?.layoutSubtreeIfNeeded()
        let point = pane.convert(position, to: nil)
        let release = try host.citationEvent(.leftMouseUp, at: point)
        app.application.postEvent(release, atStart: true)
        host.sendEvent(try host.citationEvent(.leftMouseDown, at: point))
    }

    fileprivate func verifyTyping(origin: PrismTerminalView) async throws {
        try app.type(.x, in: origin)
        let left = origin === source
        let command = SharingSplit.command + (left ? "x" : "")
        try await verifyPastedBytes(Data(command.utf8), at: input)
        try await verifyPastedBytes(left ? Data() : Data("x".utf8), at: bytes)
        #expect(clipboardUnchanged)
    }

    fileprivate func followCompleteRange(_ word: String, reader: TerminalReading) throws {
        let pane = destination
        try #require(window.makeFirstResponder(pane))
        let literal = word.replacingOccurrences(of: "\r\n", with: "\n")
        let range = (pane.string as NSString).range(of: literal)
        try #require(range.location != NSNotFound)
        pane.setSelectedRange(range)
        try #require(pane.accessibilitySelectedText() == literal)
        try app.pressSelectionButton("Show lines 1–2", in: window)
        try #require(window.firstResponder === reader.textView)
        #expect(reader.textView.accessibilitySelectedText() == SharingSplit.selected)
        #expect(clipboardUnchanged)
    }
}

extension NSWindow {
    func citationEvent(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
        try #require(
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: .command,
                timestamp: 0, windowNumber: windowNumber, context: nil, eventNumber: 0,
                clickCount: 1, pressure: 0))
    }
}
