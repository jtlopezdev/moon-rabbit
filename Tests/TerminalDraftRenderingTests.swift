// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func pairedControlsRetainContrastAndVisibleHitTargets() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try demoShell(in: home))
        defer { fixture.close() }
        let split = try SharingSplit(
            fixture, home: home, direction: .right, job: sharedForegroundReader(demoJob(in: home)))
        let window = split.window
        window.setContentSize(NSSize(width: 1060, height: 772))
        window.setCustomTabTitle("moon-rabbit")
        try await prepareReview(split)
        let draft = try #require(window.sharingSidebar?.current?.sharing)
        try comparePaneSizes(split)
        try split.control("Exact prompt").performClick(nil)
        try checkReviewControls(split, appearance: .darkAqua)
        try captureReview(window, name: "paired-prompt")
        try #require(!draft.disclosure.scroll.isHidden)
        try split.checkUndisclosed()
        try await checkCompactControls(split, draft: draft)
    }

    private func comparePaneSizes(_ split: SharingSplit) throws {
        let window = split.window
        try checkReviewControls(split, appearance: .aqua)
        try captureReview(window, name: "paired-light")
        try checkReviewControls(split, appearance: .darkAqua)
        try captureReview(window, name: "paired-dark")
        window.setContentSize(NSSize(width: 712, height: 450))
        try checkReviewControls(split, appearance: .aqua)
        let agent = split.recipient.terminal
        try #require(!agent.isHiddenOrHasHiddenAncestor && agent.rows >= 5)
        try #require(agent.string.contains("Ready for a question"))
        try #require(try split.control("Exact prompt").visibleRect.height > 0)
        try captureReview(window, name: "paired-narrow")
        window.setContentSize(NSSize(width: 1060, height: 772))
        window.contentView?.layoutSubtreeIfNeeded()
    }

    private func demoShell(in home: URL) throws -> ShellLaunchPlan {
        let plan = try SharingSplit.shell(in: home)
        let script = #"""
            bindkey -e
            printf '\033[35;1mmoon-rabbit\033[0m  main\n'
            printf '❯ make test-policy\nBuild complete\n\n'
            printf '\033[31;1m× AttentionEpisodesTests\033[0m\n'
            printf '  Two identical blocked reports\n  Expected 1 badge, got 2\n'
            printf 'Test run failed\n\n'
            PROMPT='%F{5}❯%f '
            """#
        try script.write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        return plan
    }

    private func demoJob(in home: URL) -> ShellLaunchPlan {
        let script = #"""
            /bin/stty raw -echo || exit 1
            exec 3>bytes
            printf '\033[?2004h\033[35;1mAgent session\033[0m\r\n'
            printf 'Ready for a question\r\n\r\n› '
            while IFS= read -r -k 1 byte; do printf '%s' "$byte" >&3; done
            """#
        return ShellLaunchPlan(
            executable: "/bin/zsh", arguments: ["-f", "-c", script], argumentZero: "zsh",
            directory: home.path)
    }

    private func prepareReview(_ split: SharingSplit) async throws {
        let source = split.human.terminal
        let evidence =
            "× AttentionEpisodesTests\n  Two identical blocked reports\n  Expected 1 badge, got 2"
        try await waitFor("both controlled jobs") {
            source.string.contains(evidence)
                && split.recipient.terminal.string.contains("Ready for")
        }
        try split.fixture.chooseRecipient()
        split.controller.focusOtherPane()
        let command = "git diff -- Sources/Policy/"
        try #require(split.human.send(Array(command.utf8)))
        try await waitFor("the partial command") { source.string.contains(command) }
        source.setSelectedRange((source.string as NSString).range(of: evidence))
        let reader = try split.fixture.open("Ask About Selection…")
        let editor = try #require(reader.sharing?.question.currentEditor() as? NSTextView)
        editor.insertText(
            "Why did one event produce two badges?", replacementRange: editor.selectedRange())
        try split.fixture.app.type("\u{1b}", keyCode: 53, in: editor)
        try #require(reader.textView.string == evidence)
    }

    private func checkReviewControls(_ split: SharingSplit, appearance: NSAppearance.Name) throws {
        let root = try #require(split.window.contentView)
        split.window.appearance = NSAppearance(named: appearance)
        root.layoutSubtreeIfNeeded()
        root.displayIfNeeded()
        try checkDisclosureScope(in: split, root: root)
        for title in [
            "Review Draft", "Copy for Agent", "Right pane", "3 lines", "Show Terminal",
        ] {
            let control = try split.control(title)
            try expectDraftTarget(control, in: root)
        }
        for title in ["Review Draft", "Copy for Agent"] {
            let control = try split.control(title)
            try checkSharedInk(control.convert(control.bounds, to: root), in: root)
        }
        let collapse = try split.control("Show Terminal")
        try #require(collapse.imagePosition != .imageOnly)
        try #require(collapse.visibleRect.width >= collapse.intrinsicContentSize.width)
        try checkSharedInk(collapse.convert(collapse.bounds, to: root), in: root)
    }

    private func checkDisclosureScope(in split: SharingSplit, root: NSView) throws {
        let hint = try #require(split.window.sharingSidebar?.current?.sharing?.privacy)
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

    private func checkCompactControls(_ split: SharingSplit, draft: TerminalSelectionSharing)
        async throws
    {
        let root = try #require(split.window.contentView)
        let button = try split.review()
        root.layoutSubtreeIfNeeded()
        try expectDraftTarget(button, in: root)
        try expectDraftTarget(split.control("Cancel Review"), in: root)
        try checkSharedInk(button.convert(button.bounds, to: root), in: root)
        try captureReview(split.window, name: "paired-confirm")
        try split.checkUndisclosed()
        button.performClick(nil)
        root.layoutSubtreeIfNeeded()
        try expectDraftTarget(split.control("Show Draft"), in: root)
        try #require(draft.lastQueued?.prompt == draft.prompt)
        try captureReview(split.window, name: "paired-receipt")
        try await checkRestingReceipt(in: split, root: root)
    }

    private func checkRestingReceipt(in split: SharingSplit, root: NSView) async throws {
        let panel = try #require(split.window.sharingSidebar?.panel)
        let receipt = try split.control("Last paste")
        try expectDraftTarget(receipt, in: root)
        try #require(receipt.accessibilityHelp()?.contains("without Return") == true)
        try #require(textValues(in: panel).contains("Paste queued"))
        try #require(split.window.makeFirstResponder(receipt))
        try #require(split.window.firstResponder === receipt)
        await drainTerminalCallbacks()
        try #require(split.window.firstResponder === receipt)
        try await waitFor("only the local confirmation to clear") {
            !textValues(in: panel).contains("Paste queued")
        }
        try #require(split.window.firstResponder === receipt)
        let remaining = try split.control("Last paste")
        try #require(remaining === receipt && panel.mode == .collapsed)
        try captureReview(split.window, name: "paired-resting")
        try #require(receipt.accessibilityPerformPress())
        try #require(panel.mode == .checking && split.recipient.process.sendCount == 1)
        try #require(split.fixture.board.changeCount == split.changes)
    }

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
}
