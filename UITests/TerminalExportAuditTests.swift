// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

extension TerminalAccessibilityAuditTests {
    func testEscapeFromReplacePreservesTheExistingExport() throws {
        let data = try exportOverExistingFile(replace: false)
        XCTAssertEqual(data, originalExport)
    }

    func testReplaceSavesTheReviewedScrollback() throws {
        let data = try exportOverExistingFile(replace: true)
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(text.hasSuffix("\n"))
        XCTAssertEqual(
            text.trimmingCharacters(in: .newlines),
            "fixture ready\nreview target 314159\nbefore")
    }

    private var originalExport: Data { Data("original export\n".utf8) }

    private func exportOverExistingFile(replace: Bool) throws -> Data {
        let folder = try temporaryFolder()
        let file = folder.appendingPathComponent("Scrollback.txt")
        try originalExport.write(to: file, options: .withoutOverwriting)
        let app = try launchFixture(existingExport: file).output("review target 314159")
        app.type("before").output("before")
        let panel = try exportPanel(in: app, folder: folder)
        try answerReplacement(in: app, panel: panel, file: file, approve: replace)
        try app.submit("after", expecting: "beforeafter").verify(replies: ["beforeafter"])
        // Ordinary quit waits for any pending export writes to finish.
        app.press("q", .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: folder.path),
            [file.lastPathComponent])
        return try Data(contentsOf: file)
    }

    private func answerReplacement(
        in app: XCUIApplication, panel: XCUIElement, file: URL, approve: Bool
    ) throws {
        app.press(.return)
        // The Touch Bar also exposes Replace while the sheet is visible.
        let replace = panel.buttons["Replace"].appeared()
        XCTAssertTrue(replace.isEnabled)
        XCTAssertEqual(try Data(contentsOf: file), originalExport)
        if approve {
            replace.click()
        } else {
            app.press(.escape).gone(replace)
            XCTAssertTrue(panel.buttons["Save"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
            XCTAssertEqual(try Data(contentsOf: file), originalExport)
            app.press(.escape)
        }
        app.gone(panel)
        if !approve { XCTAssertEqual(try Data(contentsOf: file), originalExport) }
    }

    private func exportPanel(in app: XCUIApplication, folder: URL) throws -> XCUIElement {
        let panel = app.press("s", [.command, .shift]).sheets.firstMatch
        panel.buttons["Save"].appeared()
        let suggestedName = NSPredicate(format: "value IN %@", ["Scrollback", "Scrollback.txt"])
        let filename = panel.textFields.matching(suggestedName).firstMatch
        // Never submit Save until the panel identifies the private test folder.
        let name = folder.lastPathComponent
        let here = NSPredicate(
            format: "value == %@ OR title == %@ OR label == %@", name, name, name)
        let location = panel.popUpButtons.matching(here).firstMatch
        let confirmed =
            location.waitForExistence(timeout: 5) && filename.exists
            && panel.buttons["Save"].isEnabled
        return try XCTUnwrap(confirmed ? panel : nil, "Save must target the private test folder")
    }
}
