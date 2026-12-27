// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    struct LongDraft {
        let title: String
        let question: String
        let lines: [String]
        let later: String
        let latest: String
        var output: String { lines.joined(separator: "\n") }

        static let suite = makeSuite()
        private static func makeSuite() -> Self {
            let lines: [String] = (1...30).map { number in
                switch number {
                case 16: "[5/9] Testing GatewayTests.AuthTests/testDenied"
                case 17: "AuthTests.swift:84: error: testDenied failed"
                case 18: "XCTAssertEqual failed: got 401, expected 403"
                case 27: "Executed 9 tests, 1 failure (0 unexpected)"
                default: "Build step \(number) completed for the GatewayPackageTests"
                }
            }
            let later = lines.joined(separator: "\n").replacingOccurrences(of: "401", with: "500")
            return Self(
                title: "Auth tests",
                question:
                    "Which test failed, what status was expected vs received, and how many tests ran? Answer briefly using only this output.",
                lines: lines, later: later, latest: "got 500")
        }

        static let upload = makeUploads()
        private static func makeUploads() -> Self {
            func output(_ delay: Int, _ elapsed: Int) -> [String] {
                (1...30).map { number in
                    switch number {
                    case 17: "HTTP 429  Retry-After: \(delay)"
                    case 24: "retry after \(elapsed) seconds"
                    default: "Upload step \(number)"
                    }
                }
            }
            let later = [20, 15, 10, 5].flatMap { output($0, 2) }.joined(separator: "\n")
            return Self(
                title: "Upload",
                question: "What delay did the server request and how long did the client wait?",
                lines: output(25, 7), later: later, latest: "Retry-After: 5")
        }

        @MainActor
        func shell(in home: URL) throws -> ShellLaunchPlan {
            let plan = try SharingSplit.shell(in: home)
            let script = """
                bindkey -e
                print 'private-before'
                print -r -- '\(output)'
                print 'private-after'
                rerun() {
                    printf '\\033[2J\\033[H'
                    print -r -- '\(later)'
                }
                PROMPT='build> '
                """
            try script.write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
            return plan
        }
    }

    func askAboutLog(_ suite: LongDraft, in split: SharingSplit, height: CGFloat = 760) async throws
        -> TerminalSelectionSharing
    {
        split.window.setContentSize(NSSize(width: 1220, height: height))
        split.window.setCustomTabTitle(suite.title)
        try await activateTestWindow(split.window)
        let pane = split.human.terminal
        try await waitFor("thirty test lines between the markers") {
            pane.string.contains(suite.output)
                && split.recipient.terminal.string.contains("input-ready")
        }
        try split.checkUndisclosed()
        try #require(split.window.makeFirstResponder(pane))
        pane.setSelectedRange((pane.string as NSString).range(of: suite.output))
        try split.checkUndisclosed()
        try split.fixture.app.pressSelectionButton("Ask", in: split.window)
        let draft = try #require(split.window.sharingSidebar?.current?.sharing)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        try split.checkUndisclosed()
        editor.insertText(suite.question, replacementRange: editor.selectedRange())
        try chooseFromDraft(in: split, draft: draft, direction: .right)
        try #require(draft.excerpt.text == suite.output && draft.excerpt.lineCount == 30)
        try #require(!draft.prompt.contains("private"))
        try split.checkUndisclosed()
        return draft
    }

    func submitKeyboardReview(
        _ draft: TerminalSelectionSharing, in split: SharingSplit, inspect: () throws -> Void = {}
    )
        async throws -> Data
    {
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        try split.fixture.app.type("\r", keyCode: UInt16(kVK_Return), in: editor)
        let button = try split.control("Insert Draft")
        try #require(split.window.firstResponder === button)
        try inspect()
        try split.checkUndisclosed()
        let prompt = draft.prompt
        let bytes = Data("\u{1b}[200~\(prompt)\u{1b}[201~".utf8)
        try #require(button.accessibilityPerformPress())
        try #require(draft.lastQueued?.prompt.utf8.elementsEqual(prompt.utf8) == true)
        try await verifyReviewedPaste(bytes, in: split, writes: 1)
        try split.fixture.app.type("\r", keyCode: UInt16(kVK_Return), in: split.recipient.terminal)
        return bytes + Data([13])
    }

    func verifyReviewedPaste(_ bytes: Data, in split: SharingSplit, writes: Int) async throws {
        let process = split.recipient.process
        try await waitFor("the approved write to complete before the independent Return") {
            process.total >= bytes.count
        }
        try checkCompletedPaste(bytes, in: split, writes: writes)
        try await verifyPastedBytes(bytes, at: split.bytes)
        try checkCompletedPaste(bytes, in: split, writes: writes)
        // Publish counts only after comparing every byte and checking the
        // writer again. A later Return must not mask a stray first write.
        print(
            "REVIEWED_INPUT writes=\(process.sendCount) completed=\(process.total) verified=\(bytes.count)"
        )
    }

    private func checkCompletedPaste(
        _ bytes: Data, in split: SharingSplit, writes: Int,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        try split.fixture.keyboard.check(sourceLocation: sourceLocation)
        let sent = split.recipient.process.sendCount
        let total = split.recipient.process.total
        guard sent != writes || total != bytes.count else { return }
        let recorded = try Data(contentsOf: split.bytes)
        let offset = zip(recorded, bytes).prefix { $0 == $1 }.count
        try #require(
            sent == writes && total == bytes.count,
            """
            Before Return, \(sent)/\(writes) writes and \(total)/\(bytes.count) completed bytes.
            The child recorded \(recorded.count) bytes with a matching prefix of \(offset).
            """, sourceLocation: sourceLocation)
    }

    func rerunLog(_ suite: LongDraft, reply: String, in split: SharingSplit)
        async throws
    {
        let pane = split.human.terminal
        try #require(split.window.makeFirstResponder(pane))
        pane.sendText("rerun\recho pending-")
        try await waitFor("a similar run with a different status code") {
            pane.string.contains(suite.latest) && pane.string.contains("echo pending-")
        }
        let echo = suite.lines.enumerated().map { "\($0.offset + 1) | \($0.element)" }.joined(
            separator: "\r\n")
        // A cursor move to row 41 clamps to the bottom on shorter displays.
        // Emit the same footer in every grid so the transcript scrolls naturally.
        let footer = String(repeating: "\r\n", count: 8) + "Follow-up> "
        let screen = "\u{1b}[2J\u{1b}[H\(echo)\r\n\r\n\(reply)\(footer)"
        try await split.recipient.presentUpdate(screen)
        try #require(split.window.firstResponder === pane && !pane.string.contains(suite.output))
    }

}
