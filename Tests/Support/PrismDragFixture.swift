// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

// NSTextView consumes drag and release inside mouseDown. Interpose only
// between events, leaving hit testing and selection to the native tracker.
final class PrismTrackingWindow: NSWindow {
    private var checkpoint: ((NSEvent.EventType) -> Void)?
    private var drags = 0

    override func nextEvent(
        matching mask: NSEvent.EventTypeMask, until expiration: Date?, inMode mode: RunLoop.Mode,
        dequeue flag: Bool
    ) -> NSEvent? {
        let event = super.nextEvent(matching: mask, until: expiration, inMode: mode, dequeue: flag)
        if flag, let event {
            if event.type == .leftMouseDragged { drags += 1 }
            if event.type == .leftMouseUp || (event.type == .leftMouseDragged && drags == 2) {
                checkpoint?(event.type)
            }
        }
        return event
    }

    func drag(
        _ view: PrismTerminalView, again: Bool = false,
        during: @escaping (NSEvent.EventType) -> Void
    ) throws {
        let range = (view.string as NSString).range(of: "ID42")
        try #require(range.location != NSNotFound)
        let layout = try #require(view.layoutManager)
        let container = try #require(view.textContainer)
        layout.ensureLayout(for: container)
        let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let box = layout.boundingRect(forGlyphRange: glyphs, in: container)
        let down = try mouse(.leftMouseDown, box.minX + 1, box.midY, view)
        let drag = try mouse(.leftMouseDragged, box.maxX - 1, box.midY, view)
        let up = try mouse(.leftMouseUp, box.maxX - 1, box.midY, view)
        drags = 0
        checkpoint = during
        defer { checkpoint = nil }
        NSApp.postEvent(up, atStart: true)
        NSApp.postEvent(drag, atStart: true)
        if again {
            NSApp.postEvent(try mouse(.leftMouseDragged, box.midX, box.midY, view), atStart: true)
        }
        view.mouseDown(with: down)
        #expect(drags == (again ? 2 : 1))
    }

    func click(_ view: PrismTerminalView) throws {
        let down = try mouse(.leftMouseDown, 4, 4, view)
        NSApp.postEvent(try mouse(.leftMouseUp, 4, 4, view), atStart: true)
        view.mouseDown(with: down)
    }

    func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ view: NSTextView)
        throws -> NSEvent
    {
        let point = NSPoint(x: x + view.textContainerOrigin.x, y: y + view.textContainerOrigin.y)
        return try #require(
            NSEvent.mouseEvent(
                with: type, location: view.convert(point, to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
    }
}

@MainActor
struct PrismDragFixture {
    let session = PrismSession(frame: NSRect(x: 0, y: 0, width: 740, height: 400))
    var view: PrismTerminalView { session.terminal }
    let window: PrismTrackingWindow
    let board = NSPasteboard.withUniqueName()
    let initial: Int

    init() throws {
        window = PrismTrackingWindow(
            contentRect: session.terminal.frame, styleMask: .titled, backing: .buffered,
            defer: false)
        try #require(board.setString("sentinel", forType: .string))
        initial = board.changeCount
        window.isReleasedWhenClosed = false
        window.contentView = view
        try #require(window.makeFirstResponder(view))
        session.isActivePane = { true }
        view.clipboard = board
    }

    func close() {
        session.close()
        window.close()
        board.releaseGlobally()
    }

    func show(_ text: String) {
        view.show(
            text.components(separatedBy: "\n").map { line in
                line.map { PrismViewCell(text: String($0)) }
            }, cursor: nil)
    }

    func expectBoard(_ value: String = "sentinel", writes: Int = 0) {
        #expect(board.changeCount == initial + writes)
        #expect(board.string(forType: .string) == value)
    }

    func expectSelection(_ text: String?) {
        let range = view.accessibilitySelectedTextRange()
        #expect(view.selectedPlainText == text)
        #expect(view.accessibilitySelectedText() == text)
        #expect(view.selectedRange() == range)
        #expect(view.accessibilitySelectedTextRanges()?.map(\.rangeValue) == [range])
        #expect(range.length == text?.utf16.count ?? 0)
        if let text {
            #expect(range.location == 8)
            #expect(view.accessibilityString(for: range) == text)
        }
    }
}
