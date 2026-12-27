// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

@MainActor
final class CodexPairFixture {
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
        fixture = SelectionFixture(plan: plan)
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

    func close() {
        fixture.close()
        try? FileManager.default.removeItem(at: home)
    }

    func offer() async throws -> NSView {
        try await waitFor("a live interactive shell") {
            self.human.terminal.string.contains("live> ")
        }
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
        let accept = try #require(alertButton("Open and Pair", in: sheet))
        accept.performClick(nil)
        try await waitFor("the new TUI and its one empty thread") {
            self.target?.evidence?.isCurrent == true
                && self.client?.bracketedPaste == true
        }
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
        try app.pressSelectionButton("Ask", in: window)
        let draft = try #require(app.delegate.readers.drafts.last?.sharing)
        try #require(draft.excerpt.text == selected)
        return draft
    }

    func review(_ draft: TerminalSelectionSharing, _ question: String) async throws -> NSButton {
        if panel?.expanded == false { try press("Show Draft") }
        draft.question.selectText(nil)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.insertText(
            question, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        try #require(draft.question.stringValue == question)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: editor)
        try await waitFor("the approved thread boundary before insertion") {
            self.panel?.preflight == nil
        }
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
        expected.append(Data("\u{1b}[200~\(prompt)\u{1b}[201~".utf8))
        writes += 1
        try await verifyInput()
        try #require(draft.lastQueued?.prompt.utf8.elementsEqual(prompt.utf8) == true)
        try #require(window.firstResponder === client?.terminal)
        try #require(panel?.checkedPaste?.button?.isEnabled == false)
    }

    func submit() async throws {
        let cli = try #require(client)
        let receipt = try #require(panel?.checkedPaste)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: cli.terminal)
        writes += 1
        expected.append(13)
        try await verifyInput()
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
        let cli = try #require(client)
        let bytes = home.appending(path: "bytes")
        try await waitFor("all approved bytes") {
            (try? Data(contentsOf: bytes).count) ?? -1 >= self.expected.count
        }
        try #require(try Data(contentsOf: bytes) == expected)
        try #require(cli.process.total == expected.count)
        try #require(cli.process.sendCount == writes)
        try #require(fixture.board.changeCount == initialChanges)
    }
}

extension TerminalDraftRecipient {
    var codexClient: CodexEvidence? { evidence?.client as? CodexEvidence }
}

extension EvidenceReceipt {
    var codexGrant: CodexGrant? { (record as? CodexEvidence.Record)?.grant }
}
