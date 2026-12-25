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
    private let reader: TerminalReadingWindow
    private let id: String

    init(app: AppFixture, pane: PrismTerminalView, question: String) throws {
        self.app = app
        self.pane = pane
        window = try #require(pane.window)
        let selection = "cache miss\nretry later"
        try #require(pane.string.contains("private-sentinel\n\(selection)\nprivate-sentinel"))
        pane.setSelectedRange((pane.string as NSString).range(of: selection))
        try Self.perform("Ask About Selection…", in: window, app: app)
        reader = try #require(app.delegate.readers.windows.last)
        let sharing = try #require(reader.sharing)
        try #require(sharing.excerpt.text == selection)
        id = sharing.excerpt.id
        let editor = try #require(sharing.question.currentEditor() as? NSTextView)
        try #require(editor.window === window && reader.textView.window === window)
        editor.insertText(question, replacementRange: editor.selectedRange())
        try app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: editor)
        try #require(window.firstResponder === pane)
    }

    func insert(in controller: TerminalWindowController, collapsedPreview: String? = nil)
        async throws
    {
        try Self.perform("Insert Shared Selection", in: window, app: app)
        try await waitForAgentSmoke("the shared selection in the agent composer", in: controller) {
            if let collapsedPreview { return pane.string.contains(collapsedPreview) }
            return pane.string.contains("\(id):1") && pane.string.contains("1 | cache miss")
                && pane.string.contains("2 | retry later")
        }
        #expect(!pane.string.contains("private-sentinel"))
    }

    func reveal() async throws {
        try await waitFor("the citation in the agent reply") { pane.string.contains("\(id):2") }
        let citation = (pane.string as NSString).range(of: "\(id):2")
        try #require(citation.location != NSNotFound)
        pane.setSelectedRange(citation)
        try Self.perform("Reveal Evidence", in: window, app: app)
        let expected = (reader.textView.string as NSString).range(of: "retry later")
        try #require(reader.textView.selectedRange() == expected)
        window.makeKeyAndOrderFront(nil)
        try #require(window.makeFirstResponder(pane))
    }

    private static func perform(_ title: String, in window: NSWindow, app: AppFixture) throws {
        // A background test host may have no AppKit key window.
        let selection = app.delegate.windowSelection
        app.delegate.windowSelection = {
            TerminalWindowSelection(key: window, main: window, ordered: [window])
        }
        defer { app.delegate.windowSelection = selection }
        let edit = try #require(app.application.mainMenu?.item(withTitle: "Edit")?.submenu)
        edit.update()
        let item = try #require(edit.item(withTitle: title))
        try #require(item.isEnabled)
        if let choices = item.submenu {
            try #require(choices.delegate?.menuNeedsUpdate?(choices) != nil)
            choices.update()
            let choice = try #require(choices.items.first)
            try #require(choice.isEnabled)
            choices.performActionForItem(at: choices.index(of: choice))
        } else {
            edit.performActionForItem(at: edit.index(of: item))
        }
    }
}
