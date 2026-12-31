// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

/// A delayed answer belongs to the paste from A. The following local question
/// uses a different reading, even though both runs begin with the same line.
@MainActor
struct SharingRerun {
    static let partial = "echo still-"
    static let lines = "cache miss\nretry succeeded"
    static let command =
        #"printf '\033[2J\033[Hprivate-B\ncache miss\nretry succeeded\nprivate-B\n'"# + "\r"
    let first: TerminalReading
    let later: TerminalReading
    let queued: SharedDraft
    let app: AppFixture

    init(_ first: TerminalReading, source: PrismTerminalView, app: AppFixture) async throws {
        self.first = first
        self.app = app
        let draft = try #require(first.sharing)
        queued = try #require(draft.lastQueued)
        let host = try #require(source.window as? TerminalWindow)
        try await Self.runAgain(in: source, host: host, app: app)
        try Self.editAndInspect(draft, first: first, queued: queued)
        try #require(host.makeFirstResponder(source))
        source.selectOccurrence(Self.lines)
        try app.pressSelectionButton("Ask", in: host)
        later = try #require(app.delegate.readers.drafts.last)
        let editor = try #require(later.sharing?.question.currentEditor() as? NSTextView)
        editor.insertText("Did it recover?", replacementRange: editor.selectedRange())
        try verifyReadings()
    }

    private static func runAgain(
        in source: PrismTerminalView, host: TerminalWindow, app: AppFixture
    ) async throws {
        try Self.completeLine(source, app: app, host: host)
        try await eventually(source.string.contains("\nprivate-xx"))
        source.sendText(Self.command)
        try await waitFor("a distinct second run in the original zsh") {
            source.string.contains("private-B\n\(Self.lines)\nprivate-B")
                && !source.string.contains("retry later")
        }
        source.sendText(Self.partial)
        try await eventually(source.string.contains(Self.partial))
    }

    private static func completeLine(
        _ source: PrismTerminalView, app: AppFixture, host: TerminalWindow
    ) throws {
        try #require(host.makeFirstResponder(source))
        for _ in 0..<2 { try app.type(.x, in: source) }
        try app.type(.enter, in: source)
    }

    func finishCommand(in source: PrismTerminalView) async throws {
        let host = try #require(source.window as? TerminalWindow)
        try #require(source.string.contains(Self.partial))
        try Self.completeLine(source, app: app, host: host)
        try await eventually(source.string.contains("\nstill-xx"))
    }

    private static func editAndInspect(
        _ draft: TerminalSelectionSharing, first: TerminalReading, queued: SharedDraft
    ) throws {
        let panel = try #require(first.sidebar?.panel)
        try #require(alertButton("Show Draft", in: panel)).performClick(nil)
        try #require(first.textView.string == SharingSplit.selected)
        try #require(draft.prompt.utf8.elementsEqual(queued.prompt.utf8))
        draft.question.selectText(nil)
        try draft.editQuestion("Edited after submission")
        let history = try #require(alertButton("Last paste", in: first.view))
        try #require(!history.isHiddenOrHasHiddenAncestor)
        history.performClick(nil)
        let text = try draft.promptView()
        try #require(draft.disclosure.showingQueued && !text.isHiddenOrHasHiddenAncestor)
        try #require(text.string.utf8.elementsEqual(queued.prompt.utf8))
        let review = try #require(alertButton("Review Draft", in: panel))
        try #require(!review.isEnabled && panel.approval == nil)
        try #require(alertButton("Show current", in: first.view)).performClick(nil)
        try #require(text.string.utf8.elementsEqual(draft.prompt.utf8) && review.isEnabled)
    }

    func verifyReadings() throws {
        try #require(app.delegate.readers.drafts == [first, later])
        try #require(later.textView.string == Self.lines)
        try #require(later.sharing?.question.stringValue == "Did it recover?")
        try #require(later.sharing?.lastQueued == nil && !later.hasTextSelection)
        try #require(later.sharing?.excerpt.id != queued.excerpt.id)
        try #require(
            first.sharing?.lastQueued?.prompt.utf8.elementsEqual(queued.prompt.utf8) == true)
        try #require(first.sharing?.question.stringValue == "Edited after submission")
        try #require(first.textView.string == SharingSplit.selected)
    }

}

extension SharingRerun {
    func exposeQuestion(in pane: PrismTerminalView, writes: AgentSmokeWrites) async throws {
        let panel = try #require(later.sidebar?.panel)
        try #require(panel.expanded && panel.sidebar.current === later)
        let collapse = try #require(alertButton("Show Terminal", in: panel))
        let before = pane.rows
        writes.begin(pane.smokeSession)
        defer { writes.finish() }
        try #require(!collapse.isHiddenOrHasHiddenAncestor && collapse.accessibilityPerformPress())
        try #require(!panel.expanded && pane.window?.firstResponder === pane)
        try #require(writes.input.isEmpty)
        try await waitFor("both options in the receiving pane") {
            pane.string.contains("› 1. Continue") && pane.string.contains("2. Stop")
        }
        try #require(writes.input.isEmpty)
        try #require(textValues(in: panel).contains("Draft · Did it recover?"))
        try verifyReadings()
        print("QUESTION_VISIBLE rows=\(before)→\(pane.rows)")
    }

    func showCurrentDraft(beside pane: PrismTerminalView) throws {
        let panel = try #require(later.sidebar?.panel)
        try #require(panel.sidebar.current === later)
        try #require(alertButton("Show Terminal", in: panel)).performClick(nil)
        try #require(!panel.expanded && pane.window?.firstResponder === pane)
        try #require(textValues(in: panel).contains("Draft · Did it recover?"))
        let show = try #require(alertButton("Show Draft", in: panel))
        try #require(!show.isHiddenOrHasHiddenAncestor)
        show.performClick(nil)
        try #require(panel.expanded && panel.sidebar.current === later)
        try #require(pane.window?.firstResponder === later.textView)
        try verifyReadings()
        try #require(alertButton("Show Terminal", in: panel)).performClick(nil)
        try #require(!panel.expanded && pane.window?.firstResponder === pane)
    }

    private func inspectQueued(beside pane: PrismTerminalView) throws {
        let draft = try #require(first.sharing)
        if let panel = first.sidebar?.panel {
            try #require(first.status.stringValue == "Line 2")
            try #require(first.status.accessibilityLabel() == "Showing line 2")
            try #require(panel.mode == .checking && !pane.isHiddenOrHasHiddenAncestor)
            try #require(draft.question.isHiddenOrHasHiddenAncestor)
            try #require(draft.disclosure.scroll.isHidden && draft.choices.isHidden)
            try #require(panel.approval == nil)
            try #require(
                alertButton("Review Draft", in: panel)?.isHiddenOrHasHiddenAncestor != false)
            try #require(alertButton("Edit Draft", in: panel)?.isHiddenOrHasHiddenAncestor == false)
        } else {
            try #require(first.status.stringValue == "Showing line 2")
        }
        let history = try #require(alertButton("Last paste", in: first.view))
        try #require(!history.isHiddenOrHasHiddenAncestor)
        history.performClick(nil)
        let text = try draft.promptView()
        try #require(!text.isHiddenOrHasHiddenAncestor && draft.disclosure.showingQueued)
        try #require(text.string.utf8.elementsEqual(queued.prompt.utf8))
        try #require(first.textView.accessibilitySelectedText() == "retry later")
    }

    func followReply(
        in pane: PrismTerminalView, inspect: () async throws -> Void = {},
        afterReturn: () async throws -> Void = {}
    ) async throws {
        let id = queued.excerpt.id
        let window = try #require(pane.window as? TerminalWindow)
        try await waitFor("the current presentation of A's answer") {
            pane.string.contains("\(id):1") && pane.string.contains("\(id):2")
                && pane.string.contains("timeout line")
                && pane.displayedRevision == pane.smokeSession.liveRevision
        }
        try verifyReadings()
        try #require(window.makeFirstResponder(pane))
        let range = (pane.string as NSString).range(of: "\(id):2")
        pane.setSelectedRange(range)
        try app.pressSelectionButton("Show line 2", in: window)
        try #require(first.textView.accessibilitySelectedText() == "retry later")
        try verifyReadings()
        try await inspect()
        try inspectQueued(beside: pane)
        try app.type(.escape, in: first.textView)
        try #require(window.firstResponder === pane)
        try await afterReturn()
        try closeAfterCheck(in: window, pane: pane)
    }

    private func closeAfterCheck(in window: NSWindow, pane: PrismTerminalView) throws {
        let id = queued.excerpt.id
        if let panel = later.sidebar?.panel {
            try #require(panel.sidebar.current === later && panel.approval == nil)
        }
        first.close()
        try #require(app.delegate.readers.resolve("\(id):2") == nil)
        try #require(app.delegate.readers.drafts == [later] && later.sharing?.lastQueued == nil)
        later.close()
        try #require(app.delegate.readers.drafts.isEmpty && window.firstResponder === pane)
    }
}

extension AppFixture {
    func pressSelectionButton(_ label: String, in window: TerminalWindow) throws {
        let selection = delegate.windowSelection
        delegate.selectWindow(window)
        defer { delegate.windowSelection = selection }
        let button = try #require(window.titlebar.ask)
        try #require(!button.isHidden && button.title == label)
        let pressed = button.accessibilityPerformPress()
        try #require(pressed, "The visible \(label) control rejected its first press.")
    }
}
