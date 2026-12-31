// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

@MainActor
struct AgentSharedSelection {
    private let app: AppFixture
    private let pane: PrismTerminalView
    private let window: TerminalWindow
    let human: PrismTerminalView
    private let reader: TerminalReading
    private let writes: AgentSmokeWrites
    private let id: String
    private let preview: String

    static func split(_ controller: TerminalWindowController, app: AppFixture) throws {
        let window = try #require(controller.window)
        window.setContentSize(NSSize(width: 720, height: 482))
        window.center()
        window.makeKeyAndOrderFront(nil)
        let human = controller.prism
        try app.press(.splitRight, in: window)
        try #require(controller.prism !== human)
    }

    init(
        app: AppFixture, agent: TerminalWindowController, question: String, writes: AgentSmokeWrites
    ) async throws {
        self.writes = writes
        self.app = app
        pane = agent.prism
        window = try #require(pane.window as? TerminalWindow)
        let human = try #require(agent.terminalPanes.first?.view as? PrismTerminalView)
        self.human = human
        try #require(human !== pane)
        try Self.perform("Use This Pane for Drafts", in: window, app: app)
        try #require(agent.draftPairing?.recipient?.pane?.view === pane)
        try app.press(.focusOtherPane, in: window)
        try #require(window.firstResponder === human)
        human.sendText(SharingSplit.command)
        try await eventually(human.string.contains(SharingSplit.command))
        writes.begin(pane.smokeSession)
        (reader, preview) = try Self.ask(about: human, question: question, app: app)
        id = try #require(reader.sharing?.excerpt.id)
        try #require(window.firstResponder === human)
        try #require(writes.input.isEmpty)
    }

    private static func ask(about source: PrismTerminalView, question: String, app: AppFixture)
        throws -> (TerminalReading, String)
    {
        let window = try #require(source.window as? TerminalWindow)
        let selection = SharingSplit.selected
        try #require(source.string.contains("private-sentinel\n\(selection)\nprivate-sentinel"))
        try selectEvidence(selection, in: source, window: window, app: app)
        let reader = try #require(app.delegate.readers.drafts.last)
        let sharing = try #require(reader.sharing)
        try #require(sharing.excerpt.text == selection)
        let editor = try #require(sharing.question.currentEditor() as? NSTextView)
        try #require(editor.window === window && reader.textView.window === window)
        editor.insertText(question, replacementRange: editor.selectedRange())
        let button = try #require(alertButton("Exact prompt", in: reader.view))
        try #require(button.accessibilityPerformPress())
        let preview = try #require(sharing.disclosure.scroll.documentView as? NSTextView)
        try #require(!preview.isHiddenOrHasHiddenAncestor && !preview.string.contains("private"))
        try #require(preview.string.utf8.elementsEqual(sharing.prompt.utf8))
        let reviewed = preview.string
        try app.type(.escape, in: editor)
        try #require(window.firstResponder === source)
        return (reader, reviewed)
    }

    func closeSource() throws {
        let controller = try #require(window.windowController as? TerminalWindowController)
        try #require(window.makeFirstResponder(human) && controller.prism === human)
        try app.press(.close, in: window)
        try #require(controller.terminalPanes.count == 1 && controller.prism === pane)
        try #require(reader.textView.string == SharingSplit.selected)
    }

    func insert(in controller: TerminalWindowController, collapsedPreview: String? = nil)
        async throws
    {
        try await reviewAndInsert()
        try await waitForAgentSmoke("the shared selection in the agent composer", in: controller) {
            if let collapsedPreview { return pane.string.contains(collapsedPreview) }
            return pane.string.contains("\(id):1") && pane.string.contains("1 | cache miss")
                && pane.string.contains("2 | retry later")
        }
        #expect(!pane.string.contains("private-sentinel"))
        try checkSinglePaste()
        writes.finish()
    }

    func rerun() async throws -> SharingRerun {
        let result = try await SharingRerun(reader, source: human, app: app)
        try #require(window.makeFirstResponder(pane))
        try #require(window.sharingSidebar?.current === result.later)
        try #require(human.string.contains(SharingRerun.partial))
        return result
    }

    private func reviewAndInsert() async throws {
        let selection = app.delegate.windowSelection
        app.delegate.selectWindow(window)
        defer { app.delegate.windowSelection = selection }
        let panel = try #require(reader.sidebar?.panel)
        try await eventually(pane.smokeSession.writer.isIdle && pane.smokeSession.bracketedPaste)
        let review = try #require(alertButton("Review Draft", in: panel))
        try #require(panel.expanded && !review.isHiddenOrHasHiddenAncestor)
        try #require(writes.input.isEmpty)
        let revision = pane.smokeSession.inputRevision
        try #require(review.accessibilityPerformPress())
        try #require(panel.approval != nil, "Review result: \(reader.status.stringValue)")
        // A separate user action must not race the focus report from review.
        try await eventually(pane.smokeSession.writer.isIdle)
        try #require(pane.smokeSession.inputRevision == revision)
        try #require(writes.input.isEmpty)
        try #require(window.firstResponder === pane && !pane.isHiddenOrHasHiddenAncestor)
        try #require(!pane.frame.intersects(panel.frame))
        let insert = try #require(
            alertButton("Insert Draft", in: panel), "After focus: \(reader.status.stringValue)")
        try #require(!insert.isHiddenOrHasHiddenAncestor)
        try #require(insert.accessibilityPerformPress())
        insert.performClick(nil)
        try checkSinglePaste()
        try #require(reader.status.accessibilityLabel()?.hasPrefix("Paste queued") == true)
        try #require(alertButton("Show Draft", in: panel) != nil)
        try #require(window.firstResponder === pane && !pane.isHidden)
    }
}

extension AgentSharedSelection {
    func checkReply(_ runs: SharingRerun, finishSourceCommand: Bool) async throws {
        try await waitFor("the scripted observations and the single follow-up") {
            pane.string.contains("Cache miss (\(id):1)")
                && pane.string.contains("Retry later (\(id):2)")
                && pane.string.contains("The cause is unclear.")
                && pane.string.contains("Can you share the timeout line?")
        }
        let other = try #require(runs.later.sharing?.excerpt.id)
        try #require(!pane.string.contains(other) && !pane.string.contains("retry succeeded"))
        writes.begin(pane.smokeSession)
        defer { writes.finish() }
        try await runs.followReply(in: pane, inspect: checkVisibleReply) {
            try await runs.answerTimeout(in: pane, writes: writes)
        }
        try #require(writes.input.isEmpty)
        await drainTerminalCallbacks()
        try #require(writes.input.isEmpty)
        if finishSourceCommand { try await runs.finishCommand(in: human) }
        try #require(window.makeFirstResponder(pane))
        let index = (pane.string as NSString).range(of: "\(id):2").location
        if index != NSNotFound { #expect(!pane.smokeSession.links.follow(at: index)) }
    }

    private func checkVisibleReply() async throws {
        let lines = [
            "Retry later (\(id):2)", "The cause is unclear.", "Can you share the timeout line?",
        ]
        await drainTerminalCallbacks()
        try await eventually(lines.allSatisfy { pane.string.contains($0) })
        for line in lines { _ = try visibleText(line, in: pane) }
        let text = reader.textView
        try #require(
            !text.isHiddenOrHasHiddenAncestor && text.accessibilitySelectedText() == "retry later")
        try assertVisibleGlyphs(text.selectedRange(), in: text)
        let rows = Int(
            pane.visibleRect.intersection(pane.bounds).height / pane.minimumViewportSize.height)
        print(
            "CHECK_VISIBLE window=\(window.frame.size) columns=\(pane.columns) visibleRows=\(rows)")
    }
}

extension AgentSharedSelection {
    private func checkSinglePaste() throws {
        let receipt = try #require(reader.sharing?.lastQueued?.prompt)
        try #require(receipt.utf8.elementsEqual(preview.utf8))
        let expected = Array("\u{1b}[200~\(preview)\u{1b}[201~".utf8)
        try #require(writes.input == [expected])
    }

    private static func perform(
        _ title: String, in window: NSWindow, app: AppFixture
    ) throws {
        // A background test host may have no AppKit key window.
        let selection = app.delegate.windowSelection
        app.delegate.selectWindow(window)
        defer { app.delegate.windowSelection = selection }
        let root = try #require(app.application.mainMenu?.item(withTitle: "Window")?.submenu)
        root.delegate?.menuNeedsUpdate?(root)
        root.update()
        let item = try #require(root.item(withTitle: title))
        try #require(item.isEnabled)
        root.performActionForItem(at: root.index(of: item))
    }
}

extension AgentSharedSelection {
    private static func selectEvidence(
        _ selection: String, in source: PrismTerminalView, window: TerminalWindow, app: AppFixture
    ) throws {
        if ProcessInfo.processInfo.environment["MOON_RABBIT_KEEP_EVIDENCE"] != "1" {
            source.setSelectedRange((source.string as NSString).range(of: selection))
            return try app.pressSelectionButton("Ask", in: window)
        }
        let original = app.delegate.windowSelection
        defer { app.delegate.windowSelection = original }
        try edit("Keep Visible Text", in: window, app: app)
        let kept = try #require(app.delegate.readers.windows.last)
        defer { kept.close() }
        let text = kept.reading.textView
        try #require(text.string.contains("private-sentinel") && text.string.contains(selection))
        source.setSelectedRange((source.string as NSString).range(of: "private-sentinel"))
        text.setSelectedRange((text.string as NSString).range(of: selection))
        try edit("Ask About Selection…", in: kept, app: app)
        try #require(source.selectedPlainText == "private-sentinel")
        try #require(app.delegate.readers.windows == [kept])
        print("Kept two lines from a private reading with a different live selection")
    }

    private static func edit(_ title: String, in window: NSWindow, app: AppFixture) throws {
        app.delegate.selectWindow(window)
        let menu = try #require(app.application.mainMenu?.item(withTitle: "Edit")?.submenu)
        menu.update()
        let item = try #require(menu.item(withTitle: title))
        try #require(item.isEnabled)
        menu.performActionForItem(at: menu.index(of: item))
    }
}
