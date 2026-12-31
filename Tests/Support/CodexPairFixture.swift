// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

@MainActor
final class CodexPairFixture: EvidenceScenario {
    let clientName = "Codex"
    let home: URL
    let fixture: SelectionFixture
    let controller: TerminalWindowController
    let window: TerminalWindow
    let human: PrismSession
    let initialChanges: Int
    var expected = Data()
    var writes = 0

    var panel: TerminalDraftPanel? { window.sharingSidebar?.panel }
    var app: AppFixture { fixture.app }
    var target: TerminalDraftRecipient? { controller.draftPairing?.recipient }
    var client: PrismSession? { target?.pane?.session as? PrismSession }
    var trace: String {
        (try? String(contentsOf: home.appending(path: "trace"), encoding: .utf8)) ?? ""
    }

    init(_ home: URL, plan: ShellLaunchPlan) throws {
        self.home = home
        let stub = home.appending(path: "peer.py")
        try CodexStub.program.write(to: stub, atomically: true, encoding: .utf8)
        fixture = SelectionFixture(plan: plan).scoped()
        initialChanges = fixture.board.changeCount
        controller = try #require(fixture.app.delegate.controllers.first)
        window = try #require(controller.terminalWindow)
        human = try #require(controller.activePane.session as? PrismSession)
        fixture.app.delegate.codexInstallation = {
            CodexInstallation(
                executable: URL(fileURLWithPath: "/usr/bin/python3"),
                arguments: ["-B", "-I", stub.path],
                environment: ["HOME": home.path, "PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"])
        }
        window.setContentSize(NSSize(width: 720, height: 482))
    }

    func offer() async throws -> NSView {
        try await eventually(self.human.terminal.string.contains("live> "))
        let menu = try #require(NSApp.windowsMenu)
        app.delegate.menuNeedsUpdate(menu)
        menu.update()
        let item = try #require(menu.item(withTitle: "Pair with Codex…"))
        try #require(item.isEnabled && !item.isHidden)
        menu.performActionForItem(at: menu.index(of: item))
        try await waitFor("the pairing disclosure") { self.window.attachedSheet != nil }
        return try #require(window.attachedSheet?.contentView)
    }

    func pair() async throws {
        let sheet = try await offer()
        let text = textValues(in: sheet).joined()
        try #require(text.contains(home.path))
        try #require(text.contains("128 KiB per turn"))
        try #require(text.contains("before confirming it matches"))
        try #require(trace.isEmpty && controller.terminalPanes.count == 1)
        try #require(alertButton("Open and Pair", in: sheet)).performClick(nil)
        try await eventually(
            self.target?.evidence?.isCurrent == true && self.client?.bracketedPaste == true)
        try #require(window.frame.size == NSSize(width: 720, height: 482))
        try #require(human !== client)
        try #require(app.delegate.readers.drafts.isEmpty)
        try #require(!trace.contains("thread/items"))
    }

    func ask(_ selected: String = SharingSplit.selected) throws -> TerminalSelectionSharing {
        try #require(window.makeFirstResponder(human.terminal))
        let text = human.terminal.string as NSString
        let range = text.range(of: selected)
        try #require(range.location != NSNotFound)
        human.terminal.setSelectedRange(range)
        let draft = try askSelection()
        try #require(draft.excerpt.text == selected)
        return draft
    }

    func askSelection() throws -> TerminalSelectionSharing {
        try app.pressSelectionButton("Ask", in: window)
        return try #require(app.delegate.readers.drafts.last?.sharing)
    }

    @discardableResult
    func edit(_ draft: TerminalSelectionSharing, _ question: String) throws -> NSTextView {
        draft.question.selectText(nil)
        let editor = try draft.editQuestion()
        editor.insertText(
            question, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        try #require(draft.question.stringValue == question)
        return editor
    }

    func review(_ draft: TerminalSelectionSharing, _ question: String) async throws -> NSButton {
        if panel?.expanded == false { try press("Show Draft") }
        let editor = try edit(draft, question)
        try app.type(.enter, in: editor)
        try await eventually(self.panel?.preflight == nil)
        let button = try #require(panel?.insertButton, "\(draft.reader?.status.stringValue ?? "")")
        try #require(button.window === window && window.firstResponder === button)
        return button
    }

    func press(_ title: String) throws {
        let panel = try #require(panel)
        let button = try #require(visibleDraftButton(title, in: panel))
        try #require(button.isEnabled && !button.isHiddenOrHasHiddenAncestor, "\(title)")
        try #require(button.accessibilityPerformPress())
    }

    func paste(_ draft: TerminalSelectionSharing, _ question: String) async throws {
        let review = try await review(draft, question)
        let prompt = draft.prompt
        try await verifyInput()
        try #require(review.accessibilityPerformPress())
        try await verifyWrite(bracketed(prompt))
        try #require(draft.lastQueued?.prompt.utf8.elementsEqual(prompt.utf8) == true)
        try #require(window.firstResponder === client?.terminal)
        try #require(panel?.checkedPaste?.button?.isEnabled == false)
    }

    func sendReturn(to client: PrismSession) async throws {
        try app.type(.enter, in: client.terminal)
        try await verifyWrite("\r")
    }

    func submit() async throws {
        let cli = try #require(client)
        let receipt = try #require(panel?.checkedPaste)
        try await sendReturn(to: cli)
        try await waitFor("the one new turn ID for \(receipt.name) without fetching its items") {
            try #require(self.panel?.checkedPaste === receipt)
            try #require(
                receipt.button?.toolTip?.contains("No matching") != true,
                "\(receipt.name), \(self.trace)")
            return receipt.button?.isEnabled == true
        }
        try #require(receipt.codexGrant != nil)
    }

    func verifyInput() async throws {
        try fixture.keyboard.check()
        try await #require(client).verifyRecordedInput(
            expected, writes: writes, at: home.appending(path: "bytes"))
        try #require(fixture.board.changeCount == initialChanges)
    }
}

extension TerminalDraftRecipient {
    var codexClient: CodexEvidence? { evidence?.client as? CodexEvidence }
}

extension EvidenceReceipt {
    var codexGrant: CodexGrant? { (record as? CodexEvidence.Record)?.grant }
}

extension TerminalWindowTests {
    func makeCodexPair() throws -> CodexPairFixture {
        let home = try temporaryHome()
        return try CodexPairFixture(home, plan: SharingSplit.shell(in: home))
    }

    func codexDraft(activate: Bool = false) async throws -> (
        CodexPairFixture, TerminalSelectionSharing
    ) {
        let pair = try makeCodexPair()
        if activate { try await activateTestWindow(pair.window) }
        try await pair.pair()
        return (pair, try pair.ask())
    }

    func submittedFailure() async throws -> (
        CodexPairFixture, TerminalSelectionSharing, EvidenceReceipt
    ) {
        let (pair, draft) = try await codexDraft()
        return (pair, draft, try await pair.offerFailure(draft))
    }
}
