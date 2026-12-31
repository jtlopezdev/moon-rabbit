// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    enum DragCheckpoint: Sendable { case release, drag, selection }

    @Test(arguments: dragUpdates)
    func prismDragRetiresChangedText(_ text: String, at checkpoint: DragCheckpoint) async throws {
        let fixture = try PrismDragFixture.showing("Build A\nID42 test\nclock 01")
        let again = checkpoint == .drag
        var changed = false
        try fixture.window.drag(fixture.view, again: again) { type in
            if checkpoint == .release {
                guard type == .leftMouseUp else { return }
            } else {
                guard fixture.view.selectedRange().length > 0, !changed else { return }
                #expect(type == (again ? .leftMouseDragged : .leftMouseUp))
            }
            fixture.expectSelection(again ? "ID" : "ID42")
            fixture.show(text)
            changed = true
            fixture.expectSelection(nil, boardUnchanged: true)
        }
        try #require(changed)
        fixture.expectSelection(nil, boardUnchanged: true)
        if checkpoint == .release {
            await drainTerminalCallbacks()
            fixture.expectSelection(nil, boardUnchanged: true)
        }
        fixture.view.copy(nil)
        fixture.expectBoard()
        if checkpoint == .release { fixture.expectSelection(nil) }
    }

    nonisolated private static let dragUpdates: [(String, DragCheckpoint)] =
        [
            ("Build B\nID88 test\nclock 02", .release)
        ]
        + [
            "Build A\nID42 test\nclock 02", "Build A\nID42 test\nclock 01\nmore",
            "Build B\nID42 test\nclock 01", "Build B\nID88 test\nclock 02",
        ]
        .flatMap { [($0, .selection), ($0, .drag)] }

    @Test
    func prismDragCannotRecoverOnAnotherDragOrReturnToOriginalText() throws {
        let original = "Build A\nID42 test"
        let fixture = try PrismDragFixture.showing(original)
        let view = fixture.view
        var events = [NSEvent.EventType]()
        try fixture.window.drag(view, again: true) { type in
            events.append(type)
            if type == .leftMouseDragged {
                fixture.expectSelection("ID")
                fixture.show("Build B\nID88 test")
            } else {
                fixture.expectNoExport()
                fixture.show(original)
            }
            fixture.expectNoExport()
        }
        try #require(events == [.leftMouseDragged, .leftMouseUp])
        fixture.expectNoExport()
        try fixture.window.drag(view) { _ in fixture.expectSelection("ID42") }
        fixture.expectSelection("ID42", boardUnchanged: true)
        view.copy(nil)
        fixture.expectBoard("ID42", writes: 1)
    }

    @Test
    func prismDragKeepsUnchangedTextUntilTheNextPresentation() throws {
        let fixture = try PrismDragFixture.showing("Build A\nID42 test")
        let view = fixture.view
        try fixture.window.drag(view) { _ in
            fixture.expectSelection("ID42")
            view.applyTheme(.moonRabbit)
            fixture.expectSelection("ID42")
        }
        fixture.expectSelection("ID42", boardUnchanged: true)
        // Services advertises legacy AppKit types, which can differ from .string.
        let types = view.writablePasteboardTypes
        let type = try #require(types.first)
        #expect(view.validRequestor(forSendType: type, returnType: nil) as? NSView === view)
        #expect(view.writeSelection(to: fixture.board, types: types))
        fixture.expectBoard("ID42", writes: 1)
        fixture.show("Build B\nID88 test")
        fixture.expectSelection(nil)
        view.copy(nil)
        fixture.expectBoard("ID42", writes: 1)
    }

    enum DragInterruption: CaseIterable {
        case cancel, focus, replacePane, close, closeWindow
    }

    enum DragChange: Sendable {
        case rewrap
        case interruption(DragInterruption)
    }

    @Test(arguments: [DragChange.rewrap] + DragInterruption.allCases.map(DragChange.interruption))
    func prismInterruptedDragCannotExport(_ change: DragChange) throws {
        let fixture = try PrismDragFixture.showing("Build A\nID42 test")
        let view = fixture.view
        var interrupted = false
        try fixture.window.drag(view) { _ in
            fixture.expectSelection("ID42")
            switch change {
            case .rewrap:
                view.showRows("Build A", "ID42 test", joins: [false, true])
                #expect(view.accessibilityValue() == "Build AID42 test")
            case .interruption(let reason): fixture.interrupt(reason)
            }
            interrupted = true
            fixture.expectNoExport()
        }
        if case .interruption = change { try #require(interrupted) }
        fixture.expectNoExport()
        if case .interruption = change { #expect(view.selectionDrag == .idle) }
    }

    @Test
    func prismClickAndAutoscrollDoNotStartAnotherSelection() throws {
        let fixture = try PrismDragFixture.showing("Build A\nID42 test")
        let view = fixture.view
        let outside = try fixture.window.mouse(.leftMouseDragged, 10, view.bounds.maxY + 20, view)
        try fixture.window.click(view)
        fixture.expectSelection(nil)
        let other = try PrismDragFixture().scoped()
        other.show("Build A\nID42 test")
        try fixture.window.drag(view) { _ in
            other.show("Build B\nID88 test")
            fixture.expectSelection("ID42")
            fixture.show("Build B\nID88 test")
            _ = view.autoscroll(with: outside)
            fixture.expectNoExport()
        }
        fixture.expectNoExport()
        other.expectBoard()
    }
}

extension PrismDragFixture {
    fileprivate func interrupt(_ reason: TerminalWindowTests.DragInterruption) {
        switch reason {
        case .cancel: view.cancelOperation(nil)
        case .focus:
            #expect(window.makeFirstResponder(nil))
            #expect(window.makeFirstResponder(view))
        case .replacePane:
            window.contentView = NSView(frame: view.frame)
            window.contentView = view
        case .close: session.close()
        case .closeWindow: window.close()
        }
    }

    fileprivate func expectNoExport() {
        expectSelection(nil)
        #expect(!session.hasTextSelection)
        let item = NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "")
        #expect(!view.validateUserInterfaceItem(item))
        #expect(!view.validateMenuItem(item))
        expectBoard()
        view.copy(item)
        expectBoard()
        let types = view.writablePasteboardTypes
        for type in types {
            #expect(view.validRequestor(forSendType: type, returnType: nil) == nil)
            #expect(!view.writeSelection(to: board, type: type))
            expectBoard()
        }
        #expect(!view.writeSelection(to: board, types: types))
        expectBoard()
    }
}

extension TerminalWindowTests {
    @Test
    func prismDragRechecksContextCopyDuringTracking() throws {
        let fixture = try PrismDragFixture.showing("Build A\nID42 test")
        let view = fixture.view
        let event = try fixture.window.mouse(.rightMouseDown, 8, view.cursorRect.height * 1.5, view)
        var dispatched = false
        try fixture.window.drag(view) { _ in
            let menu = view.menu(for: event)
            guard let copy = menu?.items.first(where: { $0.action == #selector(NSText.copy(_:)) })
            else { return }
            #expect(view.validateMenuItem(copy))
            fixture.show("Build B\nID88 test")
            #expect(!view.validateMenuItem(copy))
            dispatched = NSApp.sendAction(#selector(NSText.copy(_:)), to: view, from: copy)
            fixture.expectBoard()
        }
        #expect(dispatched)
        fixture.expectNoExport()
    }
}
