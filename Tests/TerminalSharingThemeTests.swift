// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func checkKeepsTheNamedFileAndSelectedRowAcrossThemeChanges() async throws {
        try await withFileEvidence { pair in
            let split = pair.split
            let app = split.fixture.app
            try await pair.submit(["Retry.JSON"], answer: "Run 1 `limit = 25`")
            try #require(split.window.makeFirstResponder(split.human.terminal))
            try await pair.inspect("Check", "Run 1", file: "Retry.JSON")
            let visit = try #require(pair.panel?.visit)
            try checkThemes(in: visit, menu: themeMenu(in: app))
            let reader = try #require(visit.reader)
            try app.findInResult("policy", in: reader, window: split.window)
            #expect(reader.textView.accessibilityLabel() == "Run 1 · Retry.JSON · Line 1")
            #expect(reader.textView.accessibilitySelectedText() == "policy")
            #expect(pair.client.reads == [0])
            try await pair.verifyReturnToShell()
        }
    }

    private func checkThemes(in visit: EvidenceVisit, menu: NSMenu) throws {
        let text = try #require(visit.selectedView)
        let selection = text.selectedRange()
        #expect(text.accessibilityLabel() == "Run 1 · Retry.JSON · Line 2")
        for theme in TerminalTheme.allCases {
            try selectTheme(theme, in: menu)
            let style = SharedSelectionStyle(theme)
            try #require(visit.selectedView === text)
            #expect(text.selectedRange() == selection)
            #expect(text.textColor?.usingColorSpace(.sRGB) == style.ink.usingColorSpace(.sRGB))
            #expect(
                text.backgroundColor.usingColorSpace(.sRGB) == style.paper.usingColorSpace(.sRGB))
            _ = try assertVisibleGlyphs(selection, in: text)
        }
    }

    @Test
    func detachedQuestionFollowsTheThemeMenu() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let menu = try themeMenu(in: fixture.app)
        let session = try await fixture.ready()
        try selectTheme(.mercuryMist, in: menu)
        let ask = try #require((session.view.window as? TerminalWindow)?.titlebar.ask)
        let tint = try #require(ask.contentTintColor)
        #expect(
            tint.usingColorSpace(.sRGB)
                == TerminalTheme.mercuryMist.actionColor.usingColorSpace(.sRGB))
        fixture.defaults.set("moonRabbit", forKey: "terminalTheme")
        let reader = try fixture.open("Ask About Selection…")
        let draft = try #require(reader.sharing)
        let surface = try #require(reader.view as? NSBox)
        let panel = SharedSelectionStyle(.mercuryMist).panel
        #expect(surface.fillColor.usingColorSpace(.sRGB) == panel.usingColorSpace(.sRGB))
        reader.sidebar?.detachAll()
        let window = try #require(reader.hostWindow as? TerminalReadingWindow)
        draft.question.stringValue = "Why does the test fail?"
        for theme in TerminalTheme.allCases {
            try selectTheme(theme, in: menu)
            let expected = theme.backgroundColor.usingColorSpace(.sRGB)
            #expect(window.backgroundColor.usingColorSpace(.sRGB) == expected)
            try checkQuestionText(draft.question, in: window)
        }
    }

    private func checkQuestionText(_ field: NSTextField, in window: NSWindow) throws {
        let root = try #require(window.contentView)
        let copy = try #require(alertButton("Copy for Agent", in: root))
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named: name)
            root.layoutSubtreeIfNeeded()
            root.displayIfNeeded()
            for control in [field, copy] {
                try checkSharedInk(control.convert(control.bounds, to: root), in: root)
            }
        }
    }

    @Test
    func themeChangesKeepTheQuestionAndReviewInPlace() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        split.window.setContentSize(NSSize(width: 1060, height: 772))
        try await split.pair()
        let ask = try #require(split.window.titlebar.ask)
        try expectPixels(#require(ask.image), pixels: .ask, label: "Ask")
        try #require(ask.accessibilityLabel() == "Ask About Selection")
        try #require(ask.accessibilityPerformPress())
        let draft = try #require(split.window.sharingSidebar?.current?.sharing)
        let menu = try themeMenu(in: fixture.app)
        try checkEmptyQuestion(draft, in: split, menu: menu)
        try checkEditingQuestion(draft, in: split, menu: menu)
        let expected = Data("\u{1b}[200~\(draft.prompt)\u{1b}[201~".utf8)
        let insert = try checkInsertColors(in: split, menu: menu)
        try split.checkUndisclosed()
        try #require(insert.accessibilityPerformPress())
        try await verifyReviewedPaste(expected, in: split, writes: 1)
    }

    private func checkEmptyQuestion(
        _ draft: TerminalSelectionSharing, in split: SharingSplit, menu: NSMenu
    ) throws {
        let window = split.window
        let root = try #require(window.contentView)
        let surface = try #require(draft.reader?.view as? NSBox)
        let field = draft.question
        try #require(field.currentEditor() != nil && field.stringValue.isEmpty)
        try #require(window.makeFirstResponder(draft.reader?.textView))
        for theme in TerminalTheme.allCases {
            try selectTheme(theme, in: menu)
            for name in [NSAppearance.Name.aqua, .darkAqua] {
                window.appearance = NSAppearance(named: name)
                root.layoutSubtreeIfNeeded()
                root.displayIfNeeded()
                window.effectiveAppearance.performAsCurrentDrawingAppearance {
                    let expected = SharedSelectionStyle(theme).panel
                    #expect(
                        surface.fillColor.usingColorSpace(.sRGB) == expected.usingColorSpace(.sRGB))
                }
                try checkSharedInk(field.convert(field.bounds, to: root), in: root)
                try captureReview(window, name: "\(theme.rawValue)-\(name.rawValue)")
            }
        }
    }

    private func checkEditingQuestion(
        _ draft: TerminalSelectionSharing, in split: SharingSplit, menu: NSMenu
    ) throws {
        let window = split.window
        try #require(window.makeFirstResponder(draft.question))
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.insertText("Why did this fail?", replacementRange: editor.selectedRange())
        let selection = NSRange(location: 4, length: 3)
        editor.setSelectedRange(selection)
        try selectTheme(.mercuryMist, in: menu)
        #expect(window.firstResponder === editor)
        #expect(editor.selectedRange() == selection)
        #expect(editor.string == "Why did this fail?")
        let expected = TerminalTheme.mercuryMist.foregroundColor.usingColorSpace(.sRGB)
        #expect(editor.textColor?.usingColorSpace(.sRGB) == expected)
        let typing = editor.typingAttributes[.foregroundColor] as? NSColor
        #expect(typing?.usingColorSpace(.sRGB) == expected)
        try #require(window.makeFirstResponder(draft.reader?.textView))
        #expect(draft.question.stringValue == "Why did this fail?")
    }

    private func checkInsertColors(in split: SharingSplit, menu: NSMenu) throws -> NSButton {
        let window = split.window
        let root = try #require(window.contentView)
        let insert = try split.review()
        for theme in TerminalTheme.allCases {
            try selectTheme(theme, in: menu)
            try #require(try split.control("Insert Draft") === insert)
            for name in [NSAppearance.Name.aqua, .darkAqua] {
                window.appearance = NSAppearance(named: name)
                root.layoutSubtreeIfNeeded()
                root.displayIfNeeded()
                for control in [insert, try split.control("Cancel Review")] {
                    try checkSharedInk(control.convert(control.bounds, to: root), in: root)
                }
            }
        }
        return insert
    }
}
