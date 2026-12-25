// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismDragRejectsReplacementOnRelease() async throws {
        let fixture = try PrismDragFixture()
        defer { fixture.close() }
        fixture.show("Build A\nID42 test\nclock 01")
        var released = false
        try fixture.window.drag(fixture.view) { type in
            guard type == .leftMouseUp else { return }
            released = true
            fixture.expectSelection("ID42")
            fixture.show("Build B\nID88 test\nclock 02")
            fixture.expectSelection(nil)
            fixture.expectBoard()
        }
        try #require(released)
        fixture.expectSelection(nil)
        fixture.expectBoard()
        await drainTerminalCallbacks()
        fixture.expectSelection(nil)
        fixture.expectBoard()
        fixture.view.copy(nil)
        fixture.expectBoard()
        fixture.expectSelection(nil)
    }
}

extension TerminalWindowTests {
    enum DragUpdate: CaseIterable {
        case counter, append, sameID, replacement

        var text: String {
            switch self {
            case .counter: "Build A\nID42 test\nclock 02"
            case .append: "Build A\nID42 test\nclock 01\nmore"
            case .sameID: "Build B\nID42 test\nclock 01"
            case .replacement: "Build B\nID88 test\nclock 02"
            }
        }
    }

    @Test(arguments: DragUpdate.allCases, [false, true])
    func prismDragCancelsEvenWhenTheIDSurvives(_ update: DragUpdate, again: Bool) throws {
        let fixture = try PrismDragFixture()
        defer { fixture.close() }
        fixture.show("Build A\nID42 test\nclock 01")
        var changed = false
        try fixture.window.drag(fixture.view, again: again) { type in
            guard fixture.view.selectedRange().length > 0, !changed else { return }
            #expect(type == (again ? .leftMouseDragged : .leftMouseUp))
            fixture.expectSelection(again ? "ID" : "ID42")
            fixture.show(update.text)
            changed = true
            fixture.expectSelection(nil)
            fixture.expectBoard()
        }
        try #require(changed)
        fixture.expectSelection(nil)
        fixture.expectBoard()
        fixture.view.copy(nil)
        fixture.expectBoard()
    }
}

extension TerminalWindowTests {
    @Test
    func prismDragCannotRecoverOnAnotherDragOrReturnToOriginalText() throws {
        let fixture = try PrismDragFixture()
        defer { fixture.close() }
        let view = fixture.view
        let original = "Build A\nID42 test"
        fixture.show(original)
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
        fixture.expectSelection("ID42")
        fixture.expectBoard()
        view.copy(nil)
        fixture.expectBoard("ID42", writes: 1)
    }

    @Test
    func prismDragKeepsUnchangedTextUntilTheNextPresentation() throws {
        let fixture = try PrismDragFixture()
        defer { fixture.close() }
        fixture.show("Build A\nID42 test")
        let view = fixture.view
        try fixture.window.drag(view) { _ in
            fixture.expectSelection("ID42")
            view.applyTheme(.moonRabbit)
            fixture.expectSelection("ID42")
        }
        fixture.expectSelection("ID42")
        fixture.expectBoard()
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

    @Test
    func prismDragRejectsAChangedWrapEvenWithTheSameCharacters() throws {
        let fixture = try PrismDragFixture()
        defer { fixture.close() }
        let view = fixture.view
        fixture.show("Build A\nID42 test")
        try fixture.window.drag(view) { _ in
            fixture.expectSelection("ID42")
            view.show(
                ["Build A", "ID42 test"].map { $0.map { PrismViewCell(text: String($0)) } },
                cursor: nil, joins: [false, true])
            #expect(view.accessibilityValue() == "Build AID42 test")
            fixture.expectNoExport()
        }
        fixture.expectNoExport()
    }

    enum DragInterruption: CaseIterable {
        case cancel, focus, replacePane, close, closeWindow
    }

    @Test(arguments: DragInterruption.allCases)
    func prismDragEndsWithItsOwner(_ interruption: DragInterruption) throws {
        let fixture = try PrismDragFixture()
        defer { fixture.close() }
        fixture.show("Build A\nID42 test")
        let view = fixture.view
        var interrupted = false
        try fixture.window.drag(view) { _ in
            fixture.expectSelection("ID42")
            fixture.interrupt(interruption)
            interrupted = true
            fixture.expectNoExport()
        }
        try #require(interrupted)
        fixture.expectNoExport()
        #expect(view.selectionDrag == .idle)
    }

    @Test
    func prismClickAndAutoscrollDoNotStartAnotherSelection() throws {
        let fixture = try PrismDragFixture()
        defer { fixture.close() }
        let view = fixture.view
        fixture.show("Build A\nID42 test")
        let outside = try fixture.window.mouse(.leftMouseDragged, 10, view.bounds.maxY + 20, view)
        try fixture.window.click(view)
        fixture.expectSelection(nil)
        let other = try PrismDragFixture()
        defer { other.close() }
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
        let fixture = try PrismDragFixture()
        defer { fixture.close() }
        let view = fixture.view
        fixture.show("Build A\nID42 test")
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
