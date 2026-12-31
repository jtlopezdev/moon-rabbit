// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: ["click_events=1", "cl=line"])
    func semanticPromptClickAcknowledgesOnlyAdmittedInput(mode: String) async throws {
        let home = try temporaryHome()
        let fixture = try PrismDragFixture().scoped()
        let view = fixture.view
        fixture.session.launch(rawInputReader(in: home))
        try await view.expectVisibleLine("input-ready")
        view.feed(
            text:
                "\u{1b}[H\u{1b}[2J\u{1b}]133;A;\(mode)\u{7}>\u{1b}]133;B\u{7}hi\u{1b}]7501;state=done\u{7}"
        )
        try await eventually(view.sessionStatuses.first?.hasReadyResult == true)
        let revision = fixture.session.inputRevision
        try fixture.window.click(view, column: 1, row: 1)
        #expect(fixture.session.inputRevision == revision)
        #expect(view.sessionStatuses.first?.hasReadyResult == true)
        try fixture.window.click(view, column: 1)
        #expect(fixture.session.inputRevision == revision + 1)
        #expect(view.sessionStatuses.first?.isAcknowledged == true)
        let expected = mode == "click_events=1" ? "\u{1b}[<0;2;1M" : "\u{1b}[D\u{1b}[D"
        try await verifyPastedBytes(Data(expected.utf8), at: home.appending(path: "bytes"))
        fixture.expectBoard()
    }

    @Test
    func automaticReportsPreserveThePendingResultAcrossFocusChanges() async throws {
        let home = try temporaryHome()
        let app = try HostedCommandWindow(rawInputReader(in: home)).scoped()
        let view = try await readyInputReader(in: app.controller.terminal)
        let gained = Notification(name: NSWindow.didBecomeKeyNotification, object: app.window)
        let lost = Notification(name: NSWindow.didResignKeyNotification, object: app.window)
        app.controller.windowDidBecomeKey(gained)
        view.feed(text: "\u{1b}[?1004h\u{1b}]7501;state=done\u{7}")
        try await eventually(view.sessionStatuses.first?.hasReadyResult == true)
        let revision = view.session.inputRevision
        view.feed(text: "\u{1b}[2;7H\u{1b}[6n")
        app.controller.windowDidResignKey(lost)
        app.controller.windowDidBecomeKey(gained)
        try #require(app.window.makeFirstResponder(nil))
        app.controller.windowDidBecomeKey(gained)
        try #require(app.window.makeFirstResponder(view))
        for _ in 0..<2 { app.controller.windowDidBecomeKey(gained) }
        view.feed(text: "\u{1b}[5n")
        let bytes = home.appending(path: "bytes")
        let replies = Data("\u{1b}[2;7R\u{1b}[O\u{1b}[I\u{1b}[O\u{1b}[I\u{1b}[0n".utf8)
        try await verifyPastedBytes(replies, at: bytes)
        #expect(view.session.inputRevision == revision)
        #expect(view.sessionStatuses.first?.hasReadyResult == true)
        try app.key(.return, in: view)
        try await verifyPastedBytes(replies + Data([13]), at: bytes)
        #expect(view.sessionStatuses.first?.isAcknowledged == true)
    }

    @Test
    func commandOutputSelectionSkipsEmptyAndPartialCommands() async throws {
        let app = try HostedCommandWindow(.waitingForInput).scoped()
        let view = app.controller.terminal
        let prompt = "\u{1b}]133;P\u{7}\r\u{1b}[J> "
        let start = "\u{1b}]133;C\u{7}"
        let end = "\u{1b}]133;D;0\u{7}"
        let title = "Select Last Command Output"
        view.feed(text: prompt + "first\r\n" + start + "one\r\n\r\nlast\r\n" + end + prompt)
        try app.command(title, in: "View").activate {
            view.selectedPlainText == "one\n\nlast"
        }
        view.select(0..<0)
        for output in ["", "partial"] {
            view.feed(text: "second\r\n" + start + output + end + "\r\n" + prompt)
            try #require(
                view.session.machine.commands.last(where: { $0.completed })?.outputRows == nil)
            try app.sendStaleAction(app.item(title, in: "View"))
            #expect(view.selectedPlainText == nil)
        }
    }

    @Test
    func longCommandOutputIsSelectedAcrossScrollback() throws {
        let app = try HostedCommandWindow(.waitingForInput).scoped()
        let view = app.controller.terminal
        let rows = ["status=1"] + (1...75).map { "row-\($0)" }
        let start = "\u{1b}]133;A\u{7}> run\r\n\u{1b}]133;C\u{7}"
        let finish = "\r\n\u{1b}]133;D;0\u{7}\u{1b}]133;A\u{7}> next"
        let title = "Select Last Command Output"
        view.feed(text: "fail-output\r\n" + start + rows.joined(separator: "\r\n") + finish)
        try #require(view.rows < rows.count)
        let expected = rows.joined(separator: "\n")
        try app.command(title, in: "View").activate { view.selectedPlainText == expected }
        #expect(view.visibleRowsText(0..<1) == ["status=1"])
        view.session.scroll(by: .min)
        #expect(view.accessibilitySelectedText() == expected)
        view.copy(nil)
        #expect(view.clipboard.string(forType: .string) == expected)
        let size = NSSize(width: view.bounds.width, height: 80 * view.gridCellSize.height)
        view.setFrameSize(size)
        try #require(view.rows >= rows.count)
        try app.command(title, in: "View").activate {
            view.selectedPlainText == rows.joined(separator: "\n")
        }
        #expect(view.accessibilitySelectedText() == rows.joined(separator: "\n"))
        view.copy(nil)
        #expect(view.clipboard.string(forType: .string) == rows.joined(separator: "\n"))
    }
}
