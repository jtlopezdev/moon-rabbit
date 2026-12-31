// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func pairedControlsRetainContrastAndVisibleHitTargets() async throws {
        let split = try makeSharingSplit(shell: Self.demoShell, reader: .demo)
        let window = split.window
        window.setContentSize(NSSize(width: 1060, height: 772))
        window.setCustomTabTitle("moon-rabbit")
        try await split.prepareReview()
        let draft = try #require(window.sharingSidebar?.current?.sharing)
        try split.comparePaneSizes()
        try split.click("Exact prompt")
        try split.checkReviewControls(appearance: .darkAqua)
        try captureReview(window, name: "paired-prompt")
        try #require(!draft.disclosure.scroll.isHidden)
        try split.checkUndisclosed()
        try await split.checkCompactControls(draft: draft)
    }

    private static let demoShell = #"""
        bindkey -e
        printf '\033[35;1mmoon-rabbit\033[0m  main\n'
        printf '❯ make test-policy\nBuild complete\n\n'
        printf '\033[31;1m× AttentionEpisodesTests\033[0m\n'
        printf '  Two identical blocked reports\n  Expected 1 badge, got 2\n'
        printf 'Test run failed\n\n'
        PROMPT='%F{5}❯%f '
        """#

}

extension SharingSplit {
    fileprivate func comparePaneSizes() throws {
        try checkReviewControls(appearance: .aqua)
        try captureReview(window, name: "paired-light")
        try checkReviewControls(appearance: .darkAqua)
        try captureReview(window, name: "paired-dark")
        window.setContentSize(NSSize(width: 712, height: 450))
        try checkReviewControls(appearance: .aqua)
        let agent = destination
        try #require(!agent.isHiddenOrHasHiddenAncestor && agent.rows >= 5)
        try #require(agent.string.contains("Ready for a question"))
        try #require(try control("Exact prompt").visibleRect.height > 0)
        try captureReview(window, name: "paired-narrow")
        window.setContentSize(NSSize(width: 1060, height: 772))
        window.contentView?.layoutSubtreeIfNeeded()
    }

    fileprivate func prepareReview() async throws {
        let source = self.source
        let evidence =
            "× AttentionEpisodesTests\n  Two identical blocked reports\n  Expected 1 badge, got 2"
        try await waitFor("both controlled jobs") {
            source.string.contains(evidence)
                && destination.string.contains("Ready for")
        }
        try fixture.chooseRecipient()
        controller.focusOtherPane()
        let command = "git diff -- Sources/Policy/"
        try #require(human.send(Array(command.utf8)))
        try await expectOutput(command, in: source.string)
        source.selectOccurrence(evidence)
        let reader = try fixture.open("Ask About Selection…")
        let editor = try #require(reader.sharing?.question.currentEditor() as? NSTextView)
        editor.insertText(
            "Why did one event produce two badges?", replacementRange: editor.selectedRange())
        try app.type(.escape, in: editor)
        try #require(reader.textView.string == evidence)
    }

    fileprivate func checkReviewControls(appearance: NSAppearance.Name) throws {
        let root = try #require(window.contentView)
        window.appearance = NSAppearance(named: appearance)
        root.layoutSubtreeIfNeeded()
        root.displayIfNeeded()
        try checkDisclosureScope(root: root)
        for title in [
            "Review Draft", "Copy for Agent", "Right pane", "3 lines", "Show Terminal",
        ] {
            try expectDraftTarget(self.control(title), in: root)
        }
        for title in ["Review Draft", "Copy for Agent"] {
            let control = try self.control(title)
            try root.checkDraftInk(control)
        }
        let collapse = try self.control("Show Terminal")
        try #require(collapse.imagePosition != .imageOnly)
        try #require(collapse.visibleRect.width >= collapse.intrinsicContentSize.width)
        try root.checkDraftInk(collapse)
    }

    fileprivate func checkDisclosureScope(root: NSView) throws {
        let hint = try #require(window.sharingSidebar?.current?.sharing?.privacy)
        let summary = "This draft uses your question and selected output."
        try #require(!hint.isHiddenOrHasHiddenAncestor && hint.stringValue == summary)
        try #require(hint.accessibilityValue() == summary)
        let help = try #require(hint.accessibilityHelp())
        try #require(hint.toolTip == help)
        try #require(help.contains("instructions, a reference and line numbers"))
        try #require(help.contains("CLI keeps its own history, tools and permissions"))
        try #require(hint.frame.width >= hint.intrinsicContentSize.width)
        let frame = hint.convert(hint.bounds, to: root)
        try #require(root.bounds.contains(frame))
        try checkSharedInk(frame, in: root)
    }

    fileprivate func checkCompactControls(draft: TerminalSelectionSharing) async throws {
        let root = try #require(window.contentView)
        let button = try review()
        root.layoutSubtreeIfNeeded()
        try expectDraftTarget(button, in: root)
        try expectDraftTarget(control("Cancel Review"), in: root)
        try root.checkDraftInk(button)
        try captureReview(window, name: "paired-confirm")
        try checkUndisclosed()
        button.performClick(nil)
        root.layoutSubtreeIfNeeded()
        try expectDraftTarget(control("Show Draft"), in: root)
        try #require(draft.lastQueued?.prompt == draft.prompt)
        try captureReview(window, name: "paired-receipt")
        try await checkRestingReceipt(root: root)
    }

    fileprivate func checkRestingReceipt(root: NSView) async throws {
        let panel = try #require(self.panel)
        let receipt = try control("Last paste")
        try expectDraftTarget(receipt, in: root)
        try #require(receipt.accessibilityHelp()?.contains("without Return") == true)
        try #require(textValues(in: panel).contains("Paste queued"))
        try #require(window.makeFirstResponder(receipt))
        try #require(window.firstResponder === receipt)
        await drainTerminalCallbacks()
        try #require(window.firstResponder === receipt)
        try await eventually(!textValues(in: panel).contains("Paste queued"))
        try #require(window.firstResponder === receipt)
        let remaining = try control("Last paste")
        try #require(remaining === receipt && panel.mode == .collapsed)
        try captureReview(window, name: "paired-resting")
        try #require(receipt.accessibilityPerformPress())
        try #require(panel.mode == .checking && recipientWrites == 1)
        try #require(clipboardUnchanged)
    }
}

@MainActor
private func expectDraftTarget(_ button: NSButton, in root: NSView) throws {
    let parent = try #require(root.superview)
    let point = NSPoint(x: button.bounds.midX, y: button.bounds.midY)
    let hit = root.hitTest(button.convert(point, to: parent))
    #expect(hit === button)
    #expect(button.visibleRect.contains(point))
    let labels = [
        "Right pane": "Draft destination", "3 lines": "Selection actions",
        "Review Draft": "Review Draft in Right Pane",
    ]
    let label = labels[button.title] ?? button.title
    #expect(button.cell?.accessibilityLabel() == label || button.accessibilityLabel() == label)
}

@MainActor
func captureReview(_ window: NSWindow, name: String) throws {
    guard let directory = ProcessInfo.processInfo.environment["MOON_RABBIT_DRAFT_RENDERS"]
    else { return }
    let root = try #require(window.contentView?.superview)
    root.layoutSubtreeIfNeeded()
    let image = try #require(root.bitmapImageRepForCachingDisplay(in: root.bounds))
    root.cacheDisplay(in: root.bounds, to: image)
    let png = try #require(image.representation(using: .png, properties: [:]))
    try png.write(to: URL(filePath: directory).appending(path: name + ".png"))
}
