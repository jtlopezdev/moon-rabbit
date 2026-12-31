// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    func testCheckARecordedCommandAndAskAboutOneRow() throws {
        // A UUID can have a word-sized gap between two glyphs. Exercise a
        // reproducible wrapped project name with actual spaces on the sheet.
        let home = try temporaryFolder(named: "Upload Retry Service Integration Tests")
            .resolvingSymlinksInPath()
        try writeCodexPeer(in: home)
        let board = privatePasteboard()
        let app = try launchFixture(script: codexShell, clipboard: board, codexFolder: home)
        let before = board.changeCount
        try openPairedCodex(in: app, folder: home.path)
        let body = try submitDraftInCodex(app, home: home)
        let check = app.buttons["Check Run 1"]
        XCTAssertTrue(check.waitForExistence(timeout: 5) && check.isEnabled)
        app.focusOtherPane().type("pending-").output("pending-")
        try followCodexQuotes(in: app)
        app.type("z\n").output("shell received pending-z")
        try askAboutOneRow(in: app)
        XCTAssertEqual(try Data(contentsOf: home.appending(path: "bytes")), body)
        XCTAssertEqual(board.changeCount, before)
        try verifyPeerExit(in: home, app: app)
    }

    private func verifyPeerExit(in home: URL, app: XCUIApplication) throws {
        let file = home.appending(path: "server-pid")
        let pid = try XCTUnwrap(pid_t(String(contentsOf: file, encoding: .utf8)))
        guard pid > 1 else { return XCTFail("Unexpected peer PID") }
        // Signal zero checks existence only. The test never kills a server.
        XCTAssertEqual(kill(pid, 0), 0)
        app.terminate()
        let exited = NSPredicate { _, _ in kill(pid, 0) == -1 && errno == ESRCH }
        let observed = XCTNSPredicateExpectation(predicate: exited, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [observed], timeout: 5), .completed)
    }

    private func writeCodexPeer(in home: URL) throws {
        try CodexStub.program.write(
            to: home.appending(path: "peer.py"), atomically: true, encoding: .utf8)
        let reply = #"""
            [
              {"type":"commandExecution","command":"cat policy","id":"first","cwd":"<work>",
               "status":"completed","exitCode":0,"aggregatedOutput":"use server delay\n"},
              {"type":"commandExecution","command":"./check","id":"second","cwd":"<work>",
               "status":"failed","exitCode":1,"aggregatedOutput":"private detail\nexpected 25, got 7\n"},
              {"type":"agentMessage","id":"reply","phase":"final_answer",
               "text":"Run 1 \u0060expected 25, got 7\u0060\nRun 1 \u0060use server delay\u0060"}
            ]
            """#
        try Data(reply.utf8).write(to: home.appending(path: "reply-turn-01"))
    }

    private func openPairedCodex(in app: XCUIApplication, folder: String) throws {
        app.menuBars.menuBarItems["Window"].choose("Pair with Codex…")
        // AppKit can mirror the default action onto a Touch Bar.
        let sheet = app.sheets.firstMatch
        let confirm = sheet.buttons["Open and Pair"].appeared()
        let consent = sheet.staticTexts.matching(NSPredicate(format: "value CONTAINS '128 KiB'"))
        let details = try XCTUnwrap(consent.firstMatch.value as? String)
        XCTAssertTrue(details.hasPrefix(folder + "\n\n"))
        XCTAssertTrue(details.contains("before confirming it matches"))
        let prompt = "Open a new Codex pane in this folder?"
        let labels = SheetLabels(macOS27: [details, prompt], tahoe: [prompt])
        try auditSheet(sheet, in: app, verifying: labels, wrappingFolder: folder)
        app.clickOn(confirm).output("Codex ready").focusOtherPane()
        app.selectSharedText("retry later")
        app.askAboutSelection().type("What failed?").expectValue(
            app.textFields["Question for agent"], "What failed?")
    }

    private func submitDraftInCodex(_ app: XCUIApplication, home: URL) throws -> Data {
        let bytes = home.appending(path: "bytes")
        app.press(.return).shown(app.buttons["Insert Draft"])
        XCTAssertTrue(try Data(contentsOf: bytes).isEmpty)
        app.press(.space).shown(app.buttons["Last paste"])
        let paste = try Data(contentsOf: bytes)
        let payload = String(decoding: paste, as: UTF8.self)
        XCTAssertTrue(payload.hasPrefix("\u{1b}[200~Question\nWhat failed?\n\nRun 1."))
        XCTAssertTrue(payload.hasSuffix("1 | retry later\u{1b}[201~"))
        XCTAssertFalse(payload.contains("private") || payload.contains("\r"))
        XCTAssertFalse(app.buttons["Check Run 1"].isEnabled)
        app.press(.return).output("use server delay")
        let expected = paste + Data([13])
        XCTAssertEqual(try Data(contentsOf: bytes), expected)
        return expected
    }

    private func followCodexQuotes(in app: XCUIApplication) throws {
        app.switchSharingFocus().press(.space)
        let first = app.textViews["Run 1 · exit 1 · line 2"].appeared()
        XCTAssertEqual(first.value as? String, "private detail\nexpected 25, got 7\n")
        XCTAssertTrue(app.buttons["Next"].isHittable && app.buttons["Done"].isHittable)
        XCTAssertTrue(app.descendants(matching: .any)["Source"].isHittable)
        try audit(app)
        try findInCommand(in: app)
        let other = app.tabForward(2).press(.space).textViews["Run 1 · exit 0 · line 1"].appeared()
        XCTAssertEqual(other.value as? String, "use server delay\n")
        XCTAssertFalse(app.buttons["Next"].exists)
        app.press(.escape)
    }

    private func askAboutOneRow(in app: XCUIApplication) throws {
        app.clickOn(app.buttons["Check Run 1"]).shown(app.textViews["Run 1 · exit 1 · line 2"])
        app.buttons["Ask About Selection"].click()
        let row = app.textViews["Shared selection"].appeared()
        XCTAssertEqual(row.value as? String, "expected 25, got 7")
        let question = "Which value was required?"
        app.typeText(question)
        XCTAssertFalse(app.buttons["Insert Draft"].exists)
        try auditQuestionThroughEscape(in: app, expected: question)
        XCTAssertEqual(row.value as? String, "expected 25, got 7")
    }
}

extension TerminalAccessibilityAuditTests {
    private func findInCommand(in app: XCUIApplication) throws {
        let field = app.searchFields["Find in result"]
        app.find().shown(field)
        app.type("missing").clickOn(app.buttons["Find previous"])

        let feedback = app.staticTexts["No matches"].appeared()
        XCTAssertTrue(app.buttons["Find next"].isHittable && app.buttons["Next"].isHittable)
        let result = app.textViews["Run 1 · exit 1 · line 2"]
        let window = app.windows.containing(.textView, identifier: result.label).element
        let fields = window.searchFields.matching(identifier: "Find in result")
        XCTAssertEqual(fields.count, 1)
        XCTAssertTrue(fields.element.isHittable)
        XCTAssertEqual(fields.element.value as? String, "missing")
        // AppKit shares a transient editor. Keep the query and status on
        // screen while verifying the complete tree after the editor resigns.
        try audit(app, for: .all.subtracting(.parentChild))
        result.click()
        XCTAssertTrue(feedback.exists)
        XCTAssertEqual(fields.element.value as? String, "missing")
        try audit(app)
        app.find().type("private detail").press(.return).gone(field)
        XCTAssertTrue(app.textViews["Run 1 · exit 1 · line 1"].exists)
        app.find().expectValue(field, "private detail")
        app.type("expected 25, got 7").clickOn(app.buttons["Find next"])
        XCTAssertTrue(app.textViews["Run 1 · exit 1 · line 2"].exists)
        app.find().press(.escape).gone(field)
        try audit(app)
    }

    /// A path can span three separate lines of ink without containing a space.
    /// Predict its word and line counts from the actual text and width before
    /// comparing with the screenshot. Preserve all the path's original glyphs.
    func wrappedFolder(in label: String, folder: String?, width: CGFloat) -> String {
        guard let folder, label.hasPrefix(folder + "\n\n") else { return label }
        let storage = NSTextStorage(
            string: folder, attributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize)])
        let box = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        box.lineFragmentPadding = 0
        let layout = NSLayoutManager()
        layout.addTextContainer(box)
        storage.addLayoutManager(layout)
        var lines = [String]()
        layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: box)) {
            _, _, _, glyphs, _ in
            let range = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            lines.append((folder as NSString).substring(with: range))
        }
        XCTAssertTrue(lines.joined().utf8.elementsEqual(folder.utf8))
        return lines.joined(separator: "\n") + label.dropFirst(folder.count)
    }
}

private let codexShell = #"""
    printf '\033]0;Accessibility fixture\007private before\nretry later\nprivate after\n'
    while IFS= read -r value; do printf 'shell received %s\n' "$value"; done
    """#
