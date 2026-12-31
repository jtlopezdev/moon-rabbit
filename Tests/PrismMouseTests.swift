// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismMouseRoutesButtonsDragAndMotion() async throws {
        let (fixture, file) = try await mouseReader()
        let view = fixture.view
        let target = try #require(fixture.session.targets.snapshot())
        view.feed(text: "\u{1b}[?1003;1006h\u{1b}]7501;state=done\u{7}")
        try await eventually(view.sessionStatuses.first?.hasReadyResult == true)
        let moved = try view.mouseEvent(.mouseMoved)
        view.mouseMoved(with: moved)
        view.mouseMoved(with: moved)
        await drainTerminalCallbacks()
        #expect(fixture.session.inputRevision == 0)
        #expect(view.sessionStatuses.first?.hasReadyResult == true)
        #expect(fixture.session.targets.snapshot() === target)
        try view.pressDragRelease()
        #expect(view.sessionStatuses.first?.isAcknowledged == true)
        #expect(fixture.session.targets.snapshot() !== target)
        fixture.window.setFrameOrigin(NSPoint(x: 47, y: 135))
        try view.reportSecondaryButtons()
        let motion = "\u{1b}[<35;3;2M\u{1b}[<0;3;2M\u{1b}[<32;6;3M\u{1b}[<0;6;3m"
        let right = "\u{1b}[<18;3;2M\u{1b}[<34;5;2M\u{1b}[<2;5;2m"
        let middle = "\u{1b}[<1;3;2M\u{1b}[<33;3;4M\u{1b}[<1;3;4m"
        try await view.checkPackets(motion + right + middle, at: file)
        #expect(fixture.session.inputRevision == 9)
        fixture.expectBoard()
    }

    @Test
    func prismMouseX10DeliversOnlyTheUnmodifiedPress() async throws {
        let (fixture, file) = try await mouseReader()
        let view = fixture.view
        view.feed(text: "\u{1b}[?9h")
        view.mouseMoved(with: try view.mouseEvent(.mouseMoved))
        view.mouseDown(with: try view.mouseEvent(.leftMouseDown, flags: .control))
        try view.finishDrag()
        try await view.checkPackets("\u{1b}[M #\"", at: file)
        #expect(fixture.session.inputRevision == 1)
        fixture.expectBoard()
    }

    @Test
    func prismMouseKeepsModifiersAndHistoryLocal() async throws {
        let (fixture, file) = try await mouseReader()
        let view = fixture.view
        try fixture.selectFirstWord()
        view.feed(text: "\u{1b}[?1002;1006h")
        for flags: NSEvent.ModifierFlags in [.shift, .option] {
            try fixture.selectFirstWord(flags)
        }
        var opened = [URL]()
        fixture.session.links.open = { opened.append($0) }
        view.feed(text: "\u{1b}[H\u{1b}[2Jhttps://example.org")
        try view.commandClick()
        #expect(opened.map(\.absoluteString) == ["https://example.org"])
        view.feed(text: "\rinput-ready\u{1b}[K" + String(repeating: "\r\n", count: view.rows))
        fixture.session.scroll(by: 1)
        try fixture.selectFirstWord()
        #expect(fixture.session.machine.scrolledBack == 1)
        #expect(fixture.session.inputRevision == 0)
        view.feed(text: "\u{1b}[5n")
        try await verifyPastedBytes(Data("\u{1b}[0n".utf8), at: file)
        fixture.expectBoard()
    }

    @Test
    func prismMouseDropsRetiredGestures() async throws {
        let (fixture, file) = try await mouseReader()
        let view = fixture.view
        view.feed(text: "\u{1b}[?1002;1006h")
        let down = try view.mouseEvent(.leftMouseDown)
        view.mouseDown(with: down)
        fixture.session.receive("\u{1b}[?1002l\u{1b}[?1002h")
        try view.finishDrag()
        view.mouseDown(with: down)
        fixture.session.resize(columns: view.columns - 1, rows: view.rows)
        try view.finishDrag()
        view.mouseDown(with: down)
        try #require(fixture.window.makeFirstResponder(nil))
        try #require(fixture.window.makeFirstResponder(view))
        try view.finishDrag()
        fixture.session.receive("\u{1b}[?1000h")
        view.mouseDown(with: down)
        view.feed(text: "\u{1b}]7501;state=done\u{7}")
        try await eventually(view.sessionStatuses.first?.hasReadyResult == true)
        try view.finishDrag()
        #expect(view.sessionStatuses.first?.hasReadyResult == true)
        let expected = String(repeating: "\u{1b}[<0;3;2M", count: 4) + "\u{1b}[<0;6;3m"
        try await view.checkPackets(expected, at: file)
        #expect(fixture.session.inputRevision == 5)
        fixture.expectBoard()
    }

    @Test
    func prismMouseDoesNotAcknowledgeRefusedPress() async throws {
        let (fixture, _) = try await mouseReader()
        let session = fixture.session
        let view = fixture.view
        view.feed(text: "\u{1b}[?1002;1006h\u{1b}]7501;state=done\u{7}")
        try await eventually(view.sessionStatuses.first?.hasReadyResult == true)
        let target = try #require(session.targets.snapshot())
        var sounds = 0
        session.sound = { sounds += 1 }
        session.writer.close()
        try view.pressDragRelease()
        #expect(sounds == 1)
        #expect(session.process.sendCount == 0 && session.inputRevision == 0)
        #expect(session.targets.snapshot() === target)
        #expect(view.sessionStatuses.first?.hasReadyResult == true)
        fixture.expectBoard()
    }

    @Test
    func prismMouseReportsOnlyInTheFocusedPane() async throws {
        let home = try temporaryHome()
        let app = try HostedCommandWindow(rawInputReader(in: home)).scoped()
        let left = try await readyInputReader(in: app.controller.terminal)
        // A split inherits the first pane's directory. Give it a distinct file.
        let plan = shellFixture(
            #"/bin/stty raw -echo && exec 3>right && printf 'input-ready' && exec /bin/cat >&3"#)
        try app.split(.right, launching: plan.startingIn(home.path))
        let right = try await readyInputReader(in: app.controller.terminal)
        for view in [left, right] { view.feed(text: "\u{1b}[?1003h") }
        try #require(app.window.firstResponder === right)
        left.mouseMoved(with: try left.mouseEvent(.mouseMoved))
        right.mouseMoved(with: try right.mouseEvent(.mouseMoved))
        right.mouseDown(with: try right.mouseEvent(.leftMouseDown))
        try #require(app.window.makeFirstResponder(left))
        try right.finishDrag()
        left.mouseDown(with: try left.mouseEvent(.leftMouseDown))
        left.mouseUp(with: try left.mouseEvent(.leftMouseUp))
        #expect(right.session.inputRevision == 1 && left.session.inputRevision == 2)
        let active = Data([27, 91, 77, 32, 35, 34, 27, 91, 77, 35, 35, 34])
        let previous = Data([27, 91, 77, 67, 35, 34, 27, 91, 77, 32, 35, 34])
        try await verifyPastedBytes(active, at: home.appending(path: "bytes"))
        try await verifyPastedBytes(previous, at: home.appending(path: "right"))
    }

    private func mouseReader() async throws -> (PrismDragFixture, URL) {
        let home = try temporaryHome()
        let fixture = try PrismDragFixture().scoped()
        fixture.session.launch(rawInputReader(in: home))
        try await fixture.view.expectVisibleLine("input-ready")
        return (fixture, home.appending(path: "bytes"))
    }
}

extension PrismTerminalView {
    // The status reply follows every earlier packet, even if a gesture was
    // dropped. Wait for that boundary so failures show the actual wire bytes.
    fileprivate func checkPackets(_ packets: String, at file: URL) async throws {
        let reply = "\u{1b}[0n"
        feed(text: "\u{1b}[5n")
        try await waitFor("the status reply after mouse input") {
            try Data(contentsOf: file).suffix(reply.utf8.count).elementsEqual(reply.utf8)
        }
        let bytes = try Data(contentsOf: file)
        try #require(Array(bytes) == Array((packets + reply).utf8))
    }

    func mouseEvent(
        _ type: NSEvent.EventType, column: Int = 2, row: Int = 1,
        flags: NSEvent.ModifierFlags = []
    ) throws -> NSEvent {
        let window = try #require(window)
        let cell = gridCellSize
        let center = NSPoint(
            x: (CGFloat(column) + 0.5) * cell.width, y: (CGFloat(row) + 0.5) * cell.height)
        let event = try #require(
            NSEvent.mouseEvent(
                with: type, location: convert(center, to: nil), modifierFlags: flags,
                timestamp: 1, windowNumber: window.windowNumber, context: nil, eventNumber: 1,
                clickCount: 1, pressure: 1))
        guard [.otherMouseDown, .otherMouseDragged, .otherMouseUp].contains(type) else {
            return event
        }
        return try middleButton(event)
    }

    private func middleButton(_ event: NSEvent) throws -> NSEvent {
        // A window-backed CGEvent round trip can shift a hidden window's Y.
        // Deliver a local event directly to the handler. With no window on
        // the event, its unflipped point is exactly the point the view reads.
        let type = try #require(CGEventType(rawValue: UInt32(event.type.rawValue)))
        let mouse = try #require(
            CGEvent(
                mouseEventSource: nil, mouseType: type,
                mouseCursorPosition: .zero, mouseButton: .center))
        let point = event.locationInWindow
        mouse.location = CGPoint(x: point.x, y: mouse.unflippedLocation.y - point.y)
        mouse.flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
        let middle = try #require(NSEvent(cgEvent: mouse))
        try #require(middle.window == nil)
        try #require(middle.type == event.type)
        try #require(middle.buttonNumber == 2)
        try #require(middle.locationInWindow == point)
        return middle
    }

    fileprivate func pressDragRelease() throws {
        mouseDown(with: try mouseEvent(.leftMouseDown))
        try finishDrag()
    }

    fileprivate func finishDrag() throws {
        let drag = try mouseEvent(.leftMouseDragged, column: 5, row: 2)
        mouseDragged(with: drag)
        mouseDragged(with: drag)
        mouseUp(with: try mouseEvent(.leftMouseUp, column: 5, row: 2))
    }

    fileprivate func reportSecondaryButtons() throws {
        rightMouseDown(with: try mouseEvent(.rightMouseDown, flags: .control))
        rightMouseDragged(with: try mouseEvent(.rightMouseDragged, column: 4))
        rightMouseUp(with: try mouseEvent(.rightMouseUp, column: 4))
        otherMouseDown(with: try mouseEvent(.otherMouseDown))
        otherMouseDragged(with: try mouseEvent(.otherMouseDragged, row: 3))
        otherMouseUp(with: try mouseEvent(.otherMouseUp, row: 3))
    }
}

extension PrismDragFixture {
    fileprivate func selectFirstWord(_ flags: NSEvent.ModifierFlags = []) throws {
        view.setSelectedRange(NSRange(location: 0, length: 0))
        let cell = view.gridCellSize
        let y = cell.height / 2
        try window.drag(
            view, from: NSPoint(x: 1, y: y), to: NSPoint(x: cell.width * 5 - 1, y: y),
            modifiers: flags)
        #expect(view.selectedPlainText == "input")
    }
}
