// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit

@MainActor
struct AgentSharedSelection {
    private let app: AppFixture
    private let pane: PrismTerminalView
    private let window: NSWindow
    private let reader: TerminalReading
    private let id: String

    static func split(_ controller: TerminalWindowController, app: AppFixture) throws {
        let window = try #require(controller.window)
        window.setContentSize(NSSize(width: 1240, height: 720))
        window.center()
        window.makeKeyAndOrderFront(nil)
        let human = controller.prism
        try app.press("d", keyCode: 2, in: window)
        try #require(controller.prism !== human)
    }

    init(app: AppFixture, agent: TerminalWindowController, question: String) async throws {
        self.app = app
        pane = agent.prism
        window = try #require(pane.window)
        let human = try #require(agent.terminalPanes.first?.view as? PrismTerminalView)
        try #require(human !== pane)
        try Self.perform("Use This Pane for Drafts", in: window, app: app, menu: "Window")
        try #require(agent.draftPairing?.recipient?.pane?.view === pane)
        try app.pressFocusPaneShortcut(in: window)
        try #require(window.firstResponder === human)
        human.sendText(#"printf '\033[2J\033[Hprivate-command-%s\n' "#)
        try await waitFor("the unsubmitted human command") {
            human.string.contains("private-command-")
        }
        reader = try Self.ask(about: human, question: question, app: app)
        let sharing = try #require(reader.sharing)
        id = sharing.excerpt.id
        let frozen = sharing.prompt
        for _ in 0..<2 { try app.type("x", keyCode: UInt16(kVK_ANSI_X), in: human) }
        try app.type("\r", keyCode: UInt16(kVK_Return), in: human)
        try await waitFor("the human shell to redraw") {
            human.string.contains("private-command-xx") && !human.string.contains("cache miss")
        }
        try #require(sharing.prompt.utf8.elementsEqual(frozen.utf8))
        try #require(window.firstResponder === human)
    }

    private static func ask(about source: PrismTerminalView, question: String, app: AppFixture)
        throws -> TerminalReading
    {
        let window = try #require(source.window)
        let selection = SharingSplit.selected
        try #require(source.string.contains("private-sentinel\n\(selection)\nprivate-sentinel"))
        source.setSelectedRange((source.string as NSString).range(of: selection))
        try Self.perform("Ask About Selection…", in: window, app: app)
        let reader = try #require(app.delegate.readers.drafts.last)
        let sharing = try #require(reader.sharing)
        try #require(sharing.excerpt.text == selection)
        let editor = try #require(sharing.question.currentEditor() as? NSTextView)
        try #require(editor.window === window && reader.textView.window === window)
        editor.insertText(question, replacementRange: editor.selectedRange())
        try app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: editor)
        try #require(window.firstResponder === source)
        return reader
    }

    func closeSource() throws {
        let controller = try #require(window.windowController as? TerminalWindowController)
        try app.pressFocusPaneShortcut(in: window)
        try #require(controller.prism !== pane)
        try app.press("w", keyCode: UInt16(kVK_ANSI_W), in: window)
        try #require(controller.terminalPanes.count == 1 && controller.prism === pane)
        try #require(reader.textView.string == SharingSplit.selected)
    }

    func insert(in controller: TerminalWindowController, collapsedPreview: String? = nil)
        async throws
    {
        try reviewAndInsert()
        try await waitForAgentSmoke("the shared selection in the agent composer", in: controller) {
            if let collapsedPreview { return pane.string.contains(collapsedPreview) }
            return pane.string.contains("\(id):1") && pane.string.contains("1 | cache miss")
                && pane.string.contains("2 | retry later")
        }
        #expect(!pane.string.contains("private-sentinel"))
    }

    func reveal() async throws {
        try await waitFor("the current presentation of the reply") {
            pane.string.contains("\(id):2")
                && pane.displayedRevision == pane.smokeSession.liveRevision
        }
        let citation = (pane.string as NSString).range(of: "\(id):2")
        try #require(citation.location != NSNotFound)
        pane.setSelectedRange(citation)
        try #require(pane.smokeSession.selectedReference() == "\(id):2")
        try #require(pane.smokeSession.selectionEvidence()?.isCurrent == true)
        try #require(reader.hostWindow?.canRevealTerminalTab == true)
        try Self.perform("Reveal Evidence", in: window, app: app)
        try #require(window.attachedSheet == nil)
        let expected = (reader.textView.string as NSString).range(of: "retry later")
        try #require(reader.textView.selectedRange() == expected)
        try #require(reader.textView.accessibilitySelectedText() == "retry later")
        reader.close()
        try #require(app.delegate.readers.drafts.isEmpty)
        window.makeKeyAndOrderFront(nil)
        try #require(window.makeFirstResponder(pane))
        let index = (pane.string as NSString).range(of: "\(id):2").location
        if index != NSNotFound { #expect(!pane.smokeSession.links.follow(at: index)) }
    }

    private func reviewAndInsert() throws {
        let selection = app.delegate.windowSelection
        app.delegate.windowSelection = {
            TerminalWindowSelection(key: window, main: window, ordered: [window])
        }
        defer { app.delegate.windowSelection = selection }
        let panel = try #require(reader.sidebar?.panel)
        let review = try #require(alertButton("Review in Right Pane", in: panel))
        try #require(panel.expanded && !review.isHiddenOrHasHiddenAncestor)
        try #require(!pane.isHidden && !pane.frame.intersects(panel.frame))
        review.performClick(nil)
        try #require(window.firstResponder === pane && panel.expanded)
        let insert = try #require(alertButton("Insert Draft", in: panel))
        try #require(!insert.isHiddenOrHasHiddenAncestor)
        insert.performClick(nil)
        try #require(reader.sharing?.stage.stringValue == "Paste queued")
        try #require(alertButton("Show Evidence", in: panel) != nil)
        try #require(window.firstResponder === pane && !pane.isHidden)
    }

    private static func perform(
        _ title: String, in window: NSWindow, app: AppFixture, menu: String = "Edit"
    ) throws {
        // A background test host may have no AppKit key window.
        let selection = app.delegate.windowSelection
        app.delegate.windowSelection = {
            TerminalWindowSelection(key: window, main: window, ordered: [window])
        }
        defer { app.delegate.windowSelection = selection }
        let root = try #require(app.application.mainMenu?.item(withTitle: menu)?.submenu)
        root.delegate?.menuNeedsUpdate?(root)
        root.update()
        let item = try #require(root.item(withTitle: title))
        try #require(item.isEnabled)
        root.performActionForItem(at: root.index(of: item))
    }
}
