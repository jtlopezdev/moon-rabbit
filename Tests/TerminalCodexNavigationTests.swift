// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func codexReviewRequiresAFreshSpaceAfterTheTurnCheck() async throws {
        let (pair, draft) = try await codexDraft(activate: true)
        let insert = try await pair.review(draft, "What failed?")
        try await pair.verifyInput()
        try holdSpaceAcrossReview(on: insert, app: pair.app)
        try #require(pair.client?.process.sendCount == 0 && draft.lastQueued == nil)
        await drainTerminalCallbacks()
        try await pair.verifyInput()
        try #require(pair.panel?.insertButton === insert && pair.panel?.checkedPaste == nil)
        let prompt = draft.prompt
        try pair.pressSpace(insert)
        try await pair.verifyPaste(prompt)
        try #require(pair.panel?.checkedPaste?.button?.isEnabled == false)
        try #require(pair.window.firstResponder === pair.client?.terminal)
        try await pair.submit()
        try #require(pair.requests.isEmpty)
    }

    @Test
    func theExistingSharingShortcutReachesCheckSourcesNextAndDone() async throws {
        let (pair, draft) = try await codexDraft(activate: true)
        try await pair.turn(
            1, draft, "Explain these.",
            .failure("Run 1\n\n`AssertionError: 7 != 25`\n`return min(45, delay)`"))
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

    @Test(arguments: [
        ("./tests", "./tests", 3),
        ("./lint && ./tests", "./lint &&\n./tests", 2),
        (
            "./tests --suite upload --check retries --region sfo --view detailed",
            "./tests --suite upload --check retries --region pdx --view detailed", 2
        ),
    ])
    func ambiguousCommandOutputs(first: String, second: String, matches: Int) async throws {
        let (pair, draft) = try await codexDraft()
        let reply = CodexReply.ambiguous(first, second)
        try await pair.turn(1, draft, "Which failed?", reply)
        let visit = try await pair.choices(matches)
        if first == second {
            #expect(visit.reader?.textView.selectedRange().length == 0)
            try pair.chooseRepeatedLine(in: pair.sourceMenu())
            try #require(visit.displayed?.row?.number == 3)
            try #require(visit.displayed?.source?.id == .init("second"))
            try pair.inspectRawCommand(in: visit)
            try #require(visit.hasNext)
            try await pair.inspect(.next, .input(2, "retry later"))
            try pair.press("Done")
            try await pair.verifyLastPaste(of: draft)
        } else {
            try pair.verifyNamedChoices(visit, first: first, second: second)
            try await pair.finishCheck()
        }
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
        let tab = UInt16(kVK_Tab)
        for (line, title) in [(9, "Next"), (8, "Done")] {
            try await waitFor("the quoted row \(line) after Space") {
                self.panel?.visit?.displayed?.row?.number == line
            }
            let view = try #require(panel?.visit?.selectedView)
            try #require(panel?.visit?.displayed?.row?.number == line)
            try app.type("\t", keyCode: tab, in: view)
            let source = try #require(window.firstResponder as? NSPopUpButton)
            #expect(source.accessibilityLabel() == "Source")
            if line == 9 {
                #expect(source.accessibilityValue() as? String == "Run 1 · Exit 1 · Line 9")
            }
            try app.type("\t", keyCode: tab, in: source)
            let button = try #require(window.firstResponder as? NSButton)
            try #require(button.title == title)
            if title == "Next" {
                try app.type("\t", keyCode: tab, in: button, modifiers: .shift)
                try app.type("\t", keyCode: tab, in: source)
            }
            try pressSpace(button)
        }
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

    func verifyNamedChoices(_ visit: EvidenceVisit, first: String, second: String) throws {
        let items = try sourceMenu().items.filter { $0.title.contains("Line 1") }
        let titles = items.map(\.title)
        try #require(Set(titles).count == 2 && titles.count == 2)
        let left = try #require(titles.first { $0.hasPrefix("Occurrence 1 · ") })
        let right = try #require(titles.first { $0.hasPrefix("Occurrence 2 · ") })
        #expect(left.hasSuffix(first))
        #expect(right.hasSuffix(second.replacingOccurrences(of: "\n", with: " ")))
        try chosen(right)
        #expect(
            visit.displayed?.source?.id == .init("right")
                && visit.displayed?.output == "FAIL\nsecond")
        #expect(visit.selectedView?.string == "FAIL\nsecond")
        try chosen(left)
        #expect(
            visit.displayed?.source?.id == .init("left") && visit.displayed?.source?.label == first)
        #expect(visit.selectedView?.string == "FAIL\nfirst")
        try chosen(right)
        try chosen("Command and exit status")
        #expect(visit.reader?.textView.string.hasPrefix(second + "\n\nFolder\n") == true)
        #expect(requests == ["turn-01", "turn-01"])
    }

    func chooseRepeatedLine(in menu: NSMenu) throws {
        for number in 1...2 {
            let name = "Occurrence \(number) · Run 1 · Exit 1 · Line 1 · ./tests"
            #expect(menu.item(withTitle: name) != nil)
        }
        let last = try #require(
            menu.item(withTitle: "Occurrence 2 · Run 1 · Exit 1 · Line 3 · ./tests"))
        menu.performActionForItem(at: menu.index(of: last))
    }

    func inspectRawCommand(in visit: EvidenceVisit) throws {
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

extension CodexReply {
    static func ambiguous(_ first: String, _ second: String) -> Self {
        if first == second {
            return Self(
                [
                    Command(item: "first", command: first, output: "FAIL", exit: 1),
                    Command(item: "other", command: "./other", output: "OK", exit: 0),
                    Command(item: "quiet", command: "./silent", output: "", exit: 0),
                    Command(item: "second", command: second, output: "FAIL\nagain\nFAIL", exit: 1),
                ], "Run 1 `FAIL`\nYour lines `retry later`")
        }
        return Self(
            [
                Command(item: "left", command: first, output: "FAIL\nfirst", exit: 1),
                Command(item: "right", command: second, output: "FAIL\nsecond", exit: 1),
            ], "Run 1 `FAIL`")
    }
}
