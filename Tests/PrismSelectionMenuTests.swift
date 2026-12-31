// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: ["Ask About Selection…", "Share Selection…"])
    func prismSelectionMenuOpensAskAndShare(_ title: String) async throws {
        let fixture = SelectionFixture().scoped()
        let session = try await fixture.ready()
        let before = fixture.board.changeCount
        let sends = session.process.sendCount
        let menu = try selectionContextMenu(session.terminal)
        try #require(menu.items.contains { $0.action == #selector(NSText.copy(_:)) })
        #expect(menu.item(withTitle: "Reveal Evidence") == nil)
        let item = try #require(menu.item(withTitle: title))
        try #require(item.isEnabled)
        try #require(fixture.app.delegate.readers.drafts.isEmpty)
        menu.performActionForItem(at: menu.index(of: item))
        let reader = try #require(fixture.app.delegate.readers.drafts.first)
        let sharing = try #require(reader.sharing)
        #expect(reader.textView.string == "Café 🐇\nretry later")
        #expect(reader.textView.window === session.terminal.window)
        if title == "Ask About Selection…" {
            let editor = try #require(sharing.question.currentEditor())
            #expect(reader.hostWindow?.firstResponder === editor)
        } else {
            #expect(reader.hostWindow?.firstResponder === reader.textView)
        }
        #expect(fixture.board.changeCount == before)
        #expect(session.process.sendCount == sends)
    }

    @Test
    func prismSelectionMenuRequiresTheActiveSelection() async throws {
        try await checkRegularSelectionMenu()
        let fixture = SelectionFixture().scoped()
        let session = try await fixture.ready()
        let view = session.terminal
        let range = view.selectedRange()
        let window = try #require(view.window)
        view.setSelectedRange(NSRange(location: range.location, length: 1))
        let trailing = try selectionContextMenu(view, trailing: true)
        #expect(trailing.item(withTitle: "Ask About Selection…") != nil)
        view.setSelectedRange(range)
        let selection = fixture.app.delegate.windowSelection
        fixture.app.delegate.windowSelection = {
            TerminalWindowSelection(key: nil, main: window, ordered: [window])
        }
        try expectNoSharing(in: selectionContextMenu(view))
        fixture.app.delegate.windowSelection = selection
        view.setSelectedRange(range)
        try expectNoSharing(in: selectionContextMenu(view, at: 0))
        view.select(0..<0)
        try expectNoSharing(in: selectionContextMenu(view, at: 0))
        #expect(fixture.app.delegate.readers.drafts.isEmpty)
    }

    private func checkRegularSelectionMenu() async throws {
        let session = PrismSession()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        session.terminal.clipboard = board
        let app = AppFixture(.prompt("hello")) { _ in session }
        defer { app.close() }
        try await waitFor("the regular terminal") { session.terminal.string.hasPrefix("hello") }
        session.terminal.setSelectedRange(NSRange(0..<5))
        try expectNoSharing(in: selectionContextMenu(session.terminal))
    }

    @Test
    func prismSelectionMenuRejectsChangedSelectionsAndPanes() async throws {
        let fixture = SelectionFixture().scoped()
        let original = try await fixture.ready()
        let controller = try #require(fixture.app.delegate.controllers.first)
        let plan = ShellLaunchPlan.prompt("second")
        controller.split(.right, plan: plan) { startupSession($0, copyActivity: fixture.activity) }
        let view = try #require(controller.focusedCommandSession?.view as? PrismTerminalView)
        try await waitFor("the second pane") { view.string.hasPrefix("second") }
        let range = NSRange(0..<6)
        view.setSelectedRange(range)
        let menu = try selectionContextMenu(view)
        let share = try #require(menu.item(withTitle: "Share Selection…"))
        let ask = try #require(menu.item(withTitle: "Ask About Selection…"))
        view.select(1..<5)
        try sendStaleSelectionCommand(share, in: fixture)
        view.setSelectedRange(range)
        controller.focusOtherPane()
        try #require(controller.focusedCommandSession === original)
        original.terminal.setSelectedRange(NSRange(0..<7))
        try sendStaleSelectionCommand(ask, in: fixture)
        try expectNoSharing(in: selectionContextMenu(view))
    }

    @Test
    func selectionMenuRechecksEndpointsAboveTheViewport() async throws {
        let fixture = SelectionFixture().scoped()
        let session = try await fixture.ready()
        let view = session.terminal
        session.resize(columns: 40, rows: 1)
        view.selectAll(nil)
        let projected = view.selectedRanges
        let selection = try #require(view.historySelection)
        let menu = try #require(TerminalSelectionMenu(fixture.app.delegate, for: view))
        let item = try #require(menu.items().first)
        try #require(menu.validateMenuItem(item))
        view.selectHistory(from: PrismPosition(row: 1, offset: 0), to: selection.last)
        try #require(view.selectedRanges == projected)
        #expect(!menu.validateMenuItem(item))
        try sendStaleSelectionCommand(item, in: fixture)
    }

    @Test
    func prismSelectionMenuOnlyRevealsAnOpenReference() async throws {
        let fixture = SelectionFixture().scoped()
        let session = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        let view = session.terminal
        let window = try #require(view.window)
        window.makeKeyAndOrderFront(nil)
        let citation = "\(id):2"
        try #require(session.sendText("go\n\(id):9 \(citation)\n"))
        try await view.waitForText(citation, for: "the quoted reference")
        view.setSelectedRange((view.string as NSString).range(of: "\(id):9"))
        #expect(try selectionContextMenu(view).item(withTitle: "Reveal Evidence") == nil)
        view.setSelectedRange((view.string as NSString).range(of: citation))
        let menu = try selectionContextMenu(view)
        let reveal = try #require(menu.item(withTitle: "Reveal Evidence"))
        menu.performActionForItem(at: menu.index(of: reveal))
        #expect(
            reader.textView.selectedRange()
                == (reader.textView.string as NSString).range(of: "retry later"))
        #expect(reader.status.stringValue == "Showing line 2")
        reader.close()
        try sendStaleSelectionCommand(reveal, in: fixture)
        #expect(window.attachedSheet == nil)
        #expect(try selectionContextMenu(view).item(withTitle: "Reveal Evidence") == nil)
    }

    private func sendStaleSelectionCommand(_ item: NSMenuItem, in fixture: SelectionFixture) throws
    {
        let target = try #require(item.target as? any NSMenuItemValidation)
        #expect(!target.validateMenuItem(item))
        let action = try #require(item.action)
        try #require(fixture.app.application.sendAction(action, to: item.target, from: item))
        #expect(fixture.app.delegate.readers.drafts.isEmpty)
    }

    private func expectNoSharing(in menu: NSMenu) {
        #expect(menu.item(withTitle: "Ask About Selection…") == nil)
        #expect(menu.item(withTitle: "Share Selection…") == nil)
        #expect(menu.item(withTitle: "Reveal Evidence") == nil)
    }
}

@MainActor
func selectionContextMenu(_ view: PrismTerminalView, at index: Int? = nil, trailing: Bool = false)
    throws -> NSMenu
{
    let window = try #require(view.window)
    let range = NSRange(location: index ?? view.selectedRange().location, length: 1)
    let frame = view.firstRect(forCharacterRange: range, actualRange: nil)
    try #require(!frame.isEmpty)
    let x = trailing ? frame.maxX - 1 : frame.minX + 1
    let point = window.convertPoint(fromScreen: NSPoint(x: x, y: frame.midY))
    let event = try #require(
        NSEvent.mouseEvent(
            with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
            pressure: 1))
    return view.menu(for: event) ?? NSMenu()
}
