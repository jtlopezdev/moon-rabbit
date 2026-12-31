// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

@MainActor
func visibleDraftButton(_ title: String, in view: NSView) -> NSButton? {
    if view.isHidden { return nil }
    if let button = view as? NSButton, button.title == title { return button }
    return view.subviews.lazy.compactMap { visibleDraftButton(title, in: $0) }.first
}

extension SharingSplit {
    func control(_ title: String) throws -> NSButton {
        let sidebar = try #require(window.sharingSidebar)
        let host: NSView = sidebar.panel ?? sidebar
        let button = try #require(visibleDraftButton(title, in: host))
        try #require(button.isEnabled && !button.isHiddenOrHasHiddenAncestor)
        return button
    }

    func menu(for title: String) throws -> NSMenu {
        let popup = try #require(try control(title) as? NSPopUpButton)
        return try #require(popup.menu).updatedDraftMenu()
    }

    func destinationMenu() throws -> NSMenu {
        let target = try #require(controller.draftPairing?.recipient)
        let popup = try control(target.position)
        try #require(popup.toolTip != nil && popup.accessibilityLabel() == "Draft destination")
        return try menu(for: target.position)
    }

    func disconnect() throws {
        try destinationMenu().chooseEnabled("Disconnect")
    }

    func review() throws -> NSButton {
        let target = try #require(controller.draftPairing?.recipient)
        let button = try control("Review Draft")
        try #require(
            button.accessibilityLabel() == "Review Draft in \(target.position.capitalized)")
        try #require(button.window === window && button.frame.width > 0)
        button.performClick(nil)
        try #require(controller.focusedCommandSession === recipient)
        try #require(!recipient.view.isHiddenOrHasHiddenAncestor)
        return try control("Insert Draft")
    }
}

extension TerminalWindowTests {
    func pairedSplit(
        size: NSSize? = nil, direction: SplitDirection = .right, reader: DraftReader = .raw,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws -> SharingSplit {
        let split = try makeSharingSplit(
            direction: direction, reader: reader, sourceLocation: sourceLocation)
        if let size { split.window.setContentSize(size) }
        try await split.begin(paired: true)
        return split
    }

    func collapsedCitation(sourceLocation: SourceLocation = #_sourceLocation) async throws
        -> (SharingSplit, TerminalReading, String)
    {
        let split = try await pairedSplit(sourceLocation: sourceLocation)
        let reader = try split.fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id, sourceLocation: sourceLocation)
        try split.click("Show Terminal")
        return (split, reader, id)
    }
}

extension SharingSplit {
    /// Resolve the button after each sidebar transition. For stale actions
    /// reject(_:) uses the exact button captured during the previous review.
    func click(_ labels: String...) throws {
        for label in labels { try control(label).performClick(nil) }
    }

    func insertReviewed(_ prompt: String) async throws {
        let insert = try review()
        try checkUndisclosed()
        insert.performClick(nil)
        try await expectInput(bracketed(prompt), writes: 1)
    }

    func reject(_ button: NSButton, at location: SourceLocation = #_sourceLocation) throws {
        button.performClick(nil)
        try checkUndisclosed(sourceLocation: location)
    }

    func escape(_ view: NSView, to focus: NSView, at location: SourceLocation = #_sourceLocation)
        throws
    {
        try app.type(.escape, in: view)
        try #require(window.firstResponder === focus, sourceLocation: location)
    }
}
