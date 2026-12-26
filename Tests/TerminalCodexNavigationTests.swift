// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func codexReviewRequiresAFreshSpaceAfterTheTurnCheck() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await activateTestWindow(pair.window)
        try await pair.pair()
        let draft = try pair.ask()
        let insert = try await pair.review(draft, "What failed?")
        try await pair.verifyInput()
        try holdSpaceAcrossReview(on: insert, app: pair.app)
        try #require(pair.client?.process.sendCount == 0 && draft.lastQueued == nil)
        await drainTerminalCallbacks()
        try await pair.verifyInput()
        try #require(pair.panel?.insertButton === insert && pair.panel?.checkedPaste == nil)
        let prompt = draft.prompt
        try pair.pressSpace(insert)
        pair.expected = Data("\u{1b}[200~\(prompt)\u{1b}[201~".utf8)
        pair.writes = 1
        try await pair.verifyInput()
        try #require(pair.panel?.checkedPaste?.button?.isEnabled == false)
        try #require(pair.window.firstResponder === pair.client?.terminal)
        try await pair.submit()
        try #require(pair.requests.isEmpty)
    }

    @Test
    func theExistingSharingShortcutReachesCheckSourcesNextAndDone() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await activateTestWindow(pair.window)
        try await pair.pair()
        let draft = try pair.ask()
        let commands = try CodexReply.recorded("repeatedFailure")[0].executions
        try pair.reply(
            1, commands,
            "Run 1\n\n\u{60}AssertionError: 7 != 25\u{60}\n\u{60}return min(45, delay)\u{60}")
        try await pair.paste(draft, "Explain these.")
        try await pair.submit()
        let check = try #require(pair.panel?.checkedPaste?.button)
        try #require(check.accessibilityLabel() == "Check Run 1")
        try #require(check.accessibilityHelp()?.contains("reviewed") == true)
        try pair.app.press(
            "a", keyCode: UInt16(kVK_ANSI_A), in: pair.window, modifiers: [.option, .command])
        try #require(pair.window.firstResponder === check)
        try pair.pressSpace(check)
        try await pair.verifyInput()
        try await pair.checkFocusRing()
        try #require(pair.window.firstResponder === pair.client?.terminal)
        try await pair.verifyInput()
    }

    @Test
    func chooseBetweenRepeatedRowsAndInspectTheCommandWithoutChangingTheReceipt() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let draft = try pair.ask()
        try await pair.sendAmbiguousReply(draft)
        try pair.press("Check")
        try await waitFor("the ambiguous row to require an explicit choice") {
            pair.panel?.visit?.choices.count == 3
        }
        let visit = try #require(pair.panel?.visit)
        #expect(visit.displayed == nil && visit.selectedView == nil)
        #expect(visit.reader?.textView.selectedRange().length == 0)
        let picker = try pair.sourceMenu()
        try pair.chooseRepeatedLine(in: picker)
        try #require(visit.displayed?.row?.number == 3)
        try #require(visit.displayed?.command?.item == "second")
        try pair.inspectRawCommand(in: visit)
        try #require(visit.hasNext)
        _ = try await pair.inspect(
            "Next", name: "Your lines", line: 2, item: nil, text: "retry later")
        try pair.press("Done")
        try await pair.verifyLastPaste(of: draft)
    }

    func makeCodexPair() throws -> CodexPairFixture {
        let home = try makeLoginHistoryHome()
        return try CodexPairFixture(home, plan: SharingSplit.shell(in: home))
    }
}

extension CodexPairFixture {
    func pressSpace(_ button: NSButton) throws {
        try #require(NSApp.isActive && window.isKeyWindow)
        try #require(button.isEnabled && button.window === window)
        let key = UInt16(kVK_Space)
        let up = try app.keyEvent(" ", keyCode: key, in: window, modifiers: [], eventType: .keyUp)
        app.application.postEvent(up, atStart: true)
        try app.type(" ", keyCode: key, in: button)
    }

    func checkFocusRing() async throws {
        try await waitFor("the first line in a grouped quote") {
            self.panel?.visit?.displayed?.row?.number == 9
        }
        let view = try #require(panel?.visit?.selectedView)
        try app.type("\t", keyCode: UInt16(kVK_Tab), in: view)
        let source = try #require(window.firstResponder as? NSPopUpButton)
        #expect(source.accessibilityLabel() == "Source")
        #expect(source.accessibilityValue() as? String == "Run 1 · Exit 1 · Line 9")
        try app.type("\t", keyCode: UInt16(kVK_Tab), in: source)
        let advance = try #require(window.firstResponder as? NSButton)
        try #require(advance.title == "Next")
        try app.type("\t", keyCode: UInt16(kVK_Tab), in: advance, modifiers: .shift)
        try app.type("\t", keyCode: UInt16(kVK_Tab), in: source)
        try pressSpace(advance)
        try await finishFromSecondRow()
    }

    private func finishFromSecondRow() async throws {
        try await waitFor("the second quoted row after Space") {
            self.panel?.visit?.displayed?.row?.number == 8
        }
        let second = try #require(panel?.visit?.selectedView)
        try #require(panel?.visit?.displayed?.row?.number == 8)
        try app.type("\t", keyCode: UInt16(kVK_Tab), in: second)
        let menu = try #require(window.firstResponder as? NSPopUpButton)
        try app.type("\t", keyCode: UInt16(kVK_Tab), in: menu)
        let done = try #require(window.firstResponder as? NSButton)
        try #require(done.title == "Done")
        try pressSpace(done)
        try await waitFor("Done to restore input to the source pane") {
            self.panel?.visit == nil && self.window.firstResponder === self.client?.terminal
        }
    }

    func sourceMenu() throws -> NSMenu {
        let reader = try #require(panel?.visit?.reader)
        let popup = try #require(firstSubview(NSPopUpButton.self, in: reader.view))
        let menu = try #require(popup.menu)
        menu.update()
        return menu
    }

    func chosen(_ item: String) throws {
        let menu = try sourceMenu()
        let choice = try #require(menu.item(withTitle: item))
        try #require(choice.isEnabled)
        menu.performActionForItem(at: menu.index(of: choice))
    }

    func sendAmbiguousReply(_ draft: TerminalSelectionSharing) async throws {
        let commands = [
            CodexReply.Command(item: "first", command: "./tests", output: "FAIL", exit: 1),
            CodexReply.Command(item: "other", command: "./other", output: "OK", exit: 0),
            CodexReply.Command(item: "quiet", command: "./silent", output: "", exit: 0),
            CodexReply.Command(
                item: "second", command: "./tests", output: "FAIL\nagain\nFAIL", exit: 1),
        ]
        try reply(1, commands, "Run 1 \u{60}FAIL\u{60}\nYour lines \u{60}retry later\u{60}")
        try await paste(draft, "Which failed?")
        try await submit()
    }

    func chooseRepeatedLine(in menu: NSMenu) throws {
        for name in ["Line 1 · ./tests · Occurrence 1", "Line 1 · ./tests · Occurrence 2"] {
            #expect(menu.items.contains { $0.title.hasSuffix(name) })
        }
        let last = try #require(
            menu.items.first { $0.title.hasSuffix("Line 3 · ./tests · Occurrence 2") })
        menu.performActionForItem(at: menu.index(of: last))
    }

    func inspectRawCommand(in visit: CodexVisit) throws {
        try chosen("Command and exit status")
        let raw = try #require(visit.reader?.textView.string)
        try #require(raw.hasPrefix("./tests\n") && raw.hasSuffix("Exit 1"))
        try #require(visit.selectedView == nil)
        try chosen("Run 1")
        try #require(visit.choices.count == 4 && visit.displayed == nil)
        try chosen("Run 1 · Exit 0 · ./silent")
        try #require(visit.displayed?.output == "" && visit.displayed?.row == nil)
        try chosen("Your lines")
        try #require(visit.reader?.textView.string == SharingSplit.selected)
        try #require(visit.reader?.textView.selectedRange().length == 0)
        try #require(requests == ["turn-01", "turn-01"])
    }
}
