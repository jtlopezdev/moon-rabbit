// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

// NSTextView tracks inside mouseDown and can also sample the pointer between
// events. Keep both sources local to this press. AppKit still hit-tests and
// selects the text, including any selection it restores on release.
final class PrismTrackingWindow: NSWindow {
    private var pending = [NSEvent]()
    private var pointer: NSPoint?
    private var checkpoint: ((NSEvent.EventType) -> Void)?
    private var drags = 0

    override var mouseLocationOutsideOfEventStream: NSPoint {
        pointer ?? super.mouseLocationOutsideOfEventStream
    }

    override func nextEvent(
        matching mask: NSEvent.EventTypeMask, until expiration: Date?, inMode mode: RunLoop.Mode,
        dequeue flag: Bool
    ) -> NSEvent? {
        guard let event = pending.first, mask.contains(NSEvent.EventTypeMask(type: event.type))
        else {
            return super.nextEvent(matching: mask, until: expiration, inMode: mode, dequeue: flag)
        }
        guard flag else { return event }
        pending.removeFirst()
        pointer = event.locationInWindow
        if event.type == .leftMouseDragged { drags += 1 }
        if event.type == .leftMouseUp || drags == 2 {
            checkpoint?(event.type)
        }
        return event
    }

    private func track(
        _ view: PrismTerminalView, down: NSEvent, events: [NSEvent],
        during: ((NSEvent.EventType) -> Void)? = nil
    ) {
        pending = events
        pointer = down.locationInWindow
        drags = 0
        checkpoint = during
        defer {
            pending.removeAll()
            pointer = nil
            checkpoint = nil
        }
        view.mouseDown(with: down)
        #expect(pending.isEmpty)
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
        var events = [NSEvent]()
        if again {
            events.append(try mouse(.leftMouseDragged, box.midX, box.midY, view))
        }
        events.append(try mouse(.leftMouseDragged, box.maxX - 1, box.midY, view))
        events.append(try mouse(.leftMouseUp, box.maxX - 1, box.midY, view))
        track(view, down: down, events: events, during: during)
        #expect(drags == (again ? 2 : 1))
    }

    func drag(
        _ view: PrismTerminalView, from start: NSPoint, to end: NSPoint,
        modifiers: NSEvent.ModifierFlags = [], during: ((NSEvent.EventType) -> Void)? = nil
    ) throws {
        let down = try mouse(.leftMouseDown, start.x, start.y, view, modifiers)
        let drag = try mouse(.leftMouseDragged, end.x, end.y, view, modifiers)
        let up = try mouse(.leftMouseUp, end.x, end.y, view, modifiers)
        track(view, down: down, events: [drag, up], during: during)
        #expect(drags == 1)
    }

    func click(_ view: PrismTerminalView, column: Int = 0, row: Int = 0) throws {
        let cell = try view.selectionCellSize()
        let x = (CGFloat(column) + 0.5) * cell.width
        let y = (CGFloat(row) + 0.5) * cell.height
        let down = try mouse(.leftMouseDown, x, y, view)
        let up = try mouse(.leftMouseUp, x, y, view)
        track(view, down: down, events: [up])
        #expect(drags == 0)
    }

    func mouse(
        _ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ view: NSTextView,
        _ modifiers: NSEvent.ModifierFlags = []
    ) throws -> NSEvent {
        let point = NSPoint(x: x + view.textContainerOrigin.x, y: y + view.textContainerOrigin.y)
        return try #require(
            NSEvent.mouseEvent(
                with: type, location: view.convert(point, to: nil), modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
    }
}

@MainActor
struct PrismDragFixture: TestFixture {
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

    static func showing(_ text: String) throws -> Self {
        let fixture = try Self().scoped()
        fixture.show(text)
        return fixture
    }

    func show(_ text: String) {
        view.show(text.components(separatedBy: "\n").map { prismLine($0) }, cursor: nil)
    }

    func expectBoard(_ value: String = "sentinel", writes: Int = 0) {
        #expect(board.changeCount == initial + writes)
        #expect(board.string(forType: .string) == value)
    }

    func expectSelection(_ text: String?, boardUnchanged: Bool = false) {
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
        if boardUnchanged { expectBoard() }
    }
}

extension PrismDragFixture {
    static func launchWithMenu(_ plan: ShellLaunchPlan) throws -> (
        AppFixture, PrismTerminalView, NSPasteboard
    ) {
        let fixture = try Self().scoped()
        return (fixture.installMenuAndLaunch(plan), fixture.view, fixture.board)
    }

    func installMenuAndLaunch(_ plan: ShellLaunchPlan) -> AppFixture {
        let app = AppFixture(
            unlaunched: TerminalApplicationDelegate(
                launchPlan: .emptyScript, defaults: AppFixture.isolatedDefaults(),
                makeSession: startupSession)
        ).scoped()
        NSApp.mainMenu = app.delegate.makeMenu(windowMenu: app.delegate.makeWindowMenu())
        session.launch(plan)
        return app
    }
}

extension PrismTerminalView {
    func selectionCellSize() throws -> CGSize {
        PrismViewPaint(font: try #require(font), theme: .moonRabbit, dark: false).cell
    }

    func dragSelection(from start: NSPoint, to end: NSPoint) throws {
        let window = try #require(window as? PrismTrackingWindow)
        try window.drag(self, from: start, to: end)
    }
}
