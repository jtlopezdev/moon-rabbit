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
    func pair(ready: String = "input-ready") async throws {
        try await eventually(self.recipient.terminal.string.contains(ready))
        try fixture.chooseRecipient()
        try #require(controller.draftPairing?.recipient?.pane?.session === recipient)
        try await begin(ready: ready)
    }

    func control(_ title: String) throws -> NSButton {
        let sidebar = try #require(window.sharingSidebar)
        let host: NSView = sidebar.panel ?? sidebar
        let button = try #require(visibleDraftButton(title, in: host))
        try #require(button.isEnabled && !button.isHiddenOrHasHiddenAncestor)
        return button
    }

    func menu(for title: String) throws -> NSMenu {
        let popup = try #require(try control(title) as? NSPopUpButton)
        let menu = try #require(popup.menu)
        try #require(menu.delegate?.menuNeedsUpdate?(menu) != nil)
        menu.update()
        return menu
    }

    func destinationMenu() throws -> NSMenu {
        let target = try #require(controller.draftPairing?.recipient)
        let popup = try control(target.position)
        try #require(popup.toolTip != nil && popup.accessibilityLabel() == "Draft destination")
        return try menu(for: target.position)
    }

    func disconnect() throws {
        let menu = try destinationMenu()
        let disconnect = try #require(menu.item(withTitle: "Disconnect"))
        try #require(disconnect.isEnabled)
        menu.performActionForItem(at: menu.index(of: disconnect))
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
        size: NSSize? = nil, reader: (@MainActor (URL) -> ShellLaunchPlan)? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws -> SharingSplit {
        let split = try makeSharingSplit(reader: reader, sourceLocation: sourceLocation)
        if let size { split.window.setContentSize(size) }
        try await split.pair()
        return split
    }

    func collapsedCitation(sourceLocation: SourceLocation = #_sourceLocation) async throws
        -> (SharingSplit, TerminalReading, String)
    {
        let split = try await pairedSplit(sourceLocation: sourceLocation)
        let reader = try split.fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id, sourceLocation: sourceLocation)
        try split.perform(.control("Show Terminal"))
        return (split, reader, id)
    }
}

/// Retain the exact button when testing stale actions. Resolve named controls
/// only after the preceding gesture, when the sidebar may have changed.
enum DraftAction {
    case click(NSButton)
    case press(NSButton)
    case control(String)
    case type(ViewKey, in: NSView)
    case expect(DraftExpectation)
}

enum DraftExpectation {
    case focused(NSView)
    case undisclosed
    case writes(Int)
}

extension SharingSplit {
    func perform(_ actions: DraftAction..., at location: SourceLocation = #_sourceLocation) throws {
        for action in actions { try apply(action, location) }
    }

    private func apply(_ action: DraftAction, _ location: SourceLocation) throws {
        switch action {
        case .click(let button): button.performClick(nil)
        case .press(let button):
            try #require(button.accessibilityPerformPress(), sourceLocation: location)
        case .control(let name): try control(name).performClick(nil)
        case .type(let key, let view): try fixture.app.type(key, in: view)
        case .expect(let state): try verify(state, location)
        }
    }

    private func verify(_ state: DraftExpectation, _ location: SourceLocation) throws {
        switch state {
        case .focused(let view):
            try #require(window.firstResponder === view, sourceLocation: location)
        case .undisclosed: try checkUndisclosed(sourceLocation: location)
        case .writes(let count):
            try #require(recipient.process.sendCount == count, sourceLocation: location)
        }
    }
}
