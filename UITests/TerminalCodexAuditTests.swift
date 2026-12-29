// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    @MainActor
    func testCheckARecordedCommandAndAskAboutOneRow() throws {
        // A UUID can have a word-sized gap between two glyphs. Exercise a
        // reproducible wrapped project name with actual spaces on the sheet.
        let home = try temporaryFolder(named: "Upload Retry Service Integration Tests")
            .resolvingSymlinksInPath()
        try writeCodexPeer(in: home)
        let board = NSPasteboard.withUniqueName()
        addTeardownBlock { @MainActor in board.releaseGlobally() }
        let app = try launchFixture(
            script: codexShell, clipboardName: board.name.rawValue, codexFolder: home
        )
        let before = board.changeCount
        try openPairedCodex(in: app, folder: home.path)
        let body = try submitDraftInCodex(app, home: home)
        let check = app.buttons["Check Run 1"]
        XCTAssertTrue(check.waitForExistence(timeout: 5) && check.isEnabled)
        app.typeKey("o", modifierFlags: [.command, .shift])
        app.typeText("pending-")
        expectTerminalOutput("pending-", in: app)
        try followCodexQuotes(in: app)
        app.typeText("z\n")
        expectTerminalOutput("shell received pending-z", in: app)
        try askAboutOneRow(in: app)
        XCTAssertEqual(try Data(contentsOf: home.appending(path: "bytes")), body)
        XCTAssertEqual(board.changeCount, before)
        try verifyPeerExit(in: home, app: app)
    }

    @MainActor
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

    private var codexShell: String {
        #"""
        printf '\033]0;Accessibility fixture\007private before\nretry later\nprivate after\n'
        while IFS= read -r value; do printf 'shell received %s\n' "$value"; done
        """#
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

    @MainActor
    private func openPairedCodex(in app: XCUIApplication, folder: String) throws {
        let menu = app.menuBars.menuBarItems["Window"]
        menu.click()
        menu.menuItems["Pair with Codex…"].click()
        // AppKit can mirror the default action onto a Touch Bar.
        let sheet = app.sheets.firstMatch
        let confirm = sheet.buttons["Open and Pair"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        let consent = sheet.staticTexts.matching(NSPredicate(format: "value CONTAINS '128 KiB'"))
        let details = try XCTUnwrap(consent.firstMatch.value as? String)
        XCTAssertTrue(details.hasPrefix(folder + "\n\n"))
        XCTAssertTrue(details.contains("before confirming it matches"))
        let prompt = "Open a new Codex pane in this folder?"
        let labels = SheetLabels(macOS27: [details, prompt], tahoe: [prompt])
        try auditSheet(sheet, in: app, verifying: labels, wrappingFolder: folder)
        confirm.click()
        expectTerminalOutput("Codex ready", in: app)
        app.typeKey("o", modifierFlags: [.command, .shift])
        selectSharedText("retry later", in: app)
        app.typeKey("a", modifierFlags: [.command, .shift])
        app.typeText("What failed?")
        XCTAssertEqual(app.textFields["Question for agent"].value as? String, "What failed?")
    }

    @MainActor
    private func submitDraftInCodex(_ app: XCUIApplication, home: URL) throws -> Data {
        let bytes = home.appending(path: "bytes")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.buttons["Insert Draft"].waitForExistence(timeout: 5))
        XCTAssertTrue(try Data(contentsOf: bytes).isEmpty)
        app.typeKey(.space, modifierFlags: [])
        XCTAssertTrue(app.buttons["Last paste"].waitForExistence(timeout: 5))
        let paste = try Data(contentsOf: bytes)
        let payload = String(decoding: paste, as: UTF8.self)
        XCTAssertTrue(payload.hasPrefix("\u{1b}[200~Question\nWhat failed?\n\nRun 1."))
        XCTAssertTrue(payload.hasSuffix("1 | retry later\u{1b}[201~"))
        XCTAssertFalse(payload.contains("private") || payload.contains("\r"))
        XCTAssertFalse(app.buttons["Check Run 1"].isEnabled)
        app.typeKey(.return, modifierFlags: [])
        expectTerminalOutput("use server delay", in: app)
        let expected = paste + Data([13])
        XCTAssertEqual(try Data(contentsOf: bytes), expected)
        return expected
    }

    @MainActor
    private func followCodexQuotes(in app: XCUIApplication) throws {
        app.typeKey("a", modifierFlags: [.command, .option])
        app.typeKey(.space, modifierFlags: [])
        let first = app.textViews["Run 1 · exit 1 · line 2"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertEqual(first.value as? String, "private detail\nexpected 25, got 7\n")
        XCTAssertTrue(app.buttons["Next"].isHittable && app.buttons["Done"].isHittable)
        XCTAssertTrue(app.descendants(matching: .any)["Source"].isHittable)
        try audit(app)
        try findInCommand(in: app)
        app.typeKey(.tab, modifierFlags: [])
        app.typeKey(.tab, modifierFlags: [])
        app.typeKey(.space, modifierFlags: [])
        let other = app.textViews["Run 1 · exit 0 · line 1"]
        XCTAssertTrue(other.waitForExistence(timeout: 5))
        XCTAssertEqual(other.value as? String, "use server delay\n")
        XCTAssertFalse(app.buttons["Next"].exists)
        app.typeKey(.escape, modifierFlags: [])
    }

    @MainActor
    private func askAboutOneRow(in app: XCUIApplication) throws {
        app.buttons["Check Run 1"].click()
        XCTAssertTrue(app.textViews["Run 1 · exit 1 · line 2"].waitForExistence(timeout: 5))
        app.buttons["Ask About Selection"].click()
        let row = app.textViews["Shared selection"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(row.value as? String, "expected 25, got 7")
        let question = "Which value was required?"
        app.typeText(question)
        XCTAssertFalse(app.buttons["Insert Draft"].exists)
        try auditQuestionThroughEscape(in: app, expected: question)
        XCTAssertEqual(row.value as? String, "expected 25, got 7")
    }
}

extension TerminalAccessibilityAuditTests {
    @MainActor
    private func findInCommand(in app: XCUIApplication) throws {
        let field = app.searchFields["Find in result"]
        app.typeKey("f", modifierFlags: .command)
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.typeText("missing")
        app.buttons["Find previous"].click()
        try checkMissingResult(in: app)
        app.typeKey("f", modifierFlags: .command)
        app.typeText("private detail")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.textViews["Run 1 · exit 1 · line 1"].exists)
        app.typeKey("f", modifierFlags: .command)
        XCTAssertEqual(field.value as? String, "private detail")
        app.typeText("expected 25, got 7")
        app.buttons["Find next"].click()
        XCTAssertTrue(app.textViews["Run 1 · exit 1 · line 2"].exists)
        app.typeKey("f", modifierFlags: .command)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        try audit(app)
    }

    @MainActor
    private func checkMissingResult(in app: XCUIApplication) throws {
        let feedback = app.staticTexts["No matches"]
        XCTAssertTrue(feedback.waitForExistence(timeout: 5))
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
    }

    /// A path can span three separate lines of ink without containing a space.
    /// Predict its word and line counts from the actual text and width before
    /// comparing with the screenshot. Preserve all the path's original glyphs.
    @MainActor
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
