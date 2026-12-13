// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

extension TerminalAccessibilityAuditTests {
    @MainActor
    func testEscapeFromReplacePreservesTheExistingExport() throws {
        let folder = try temporaryFolder()
        let file = folder.appendingPathComponent("Scrollback.txt")
        let original = Data("original export\n".utf8)
        try original.write(to: file, options: .withoutOverwriting)
        let app = try launchFixture(existingExport: file)
        app.typeText("before")
        expectTerminalOutput("before", in: app)
        let panel = try exportPanel(in: app, folder: folder)
        try cancelReplacement(in: app, panel: panel, file: file, original: original)
        app.typeText("after\n")
        expectTerminalOutput("fixture received beforeafter", in: app)
        try expectReplies(["beforeafter"], in: app.textViews.element)
        // Ordinary quit waits for any pending export writes to finish.
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        XCTAssertEqual(try Data(contentsOf: file), original)
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: folder.path),
            [file.lastPathComponent])
    }

    @MainActor
    private func cancelReplacement(
        in app: XCUIApplication, panel: XCUIElement, file: URL, original: Data
    ) throws {
        app.typeKey(.return, modifierFlags: [])
        // The Touch Bar also exposes Replace while the sheet is visible.
        let replace = panel.buttons["Replace"]
        XCTAssertTrue(replace.waitForExistence(timeout: 5))
        XCTAssertTrue(replace.isEnabled)
        XCTAssertEqual(try Data(contentsOf: file), original)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(replace.waitForNonExistence(timeout: 5))
        XCTAssertTrue(panel.buttons["Save"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
        XCTAssertEqual(try Data(contentsOf: file), original)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
        XCTAssertEqual(try Data(contentsOf: file), original)
    }

    @MainActor
    private func exportPanel(in app: XCUIApplication, folder: URL) throws -> XCUIElement {
        app.typeKey("s", modifierFlags: [.command, .shift])
        let panel = app.sheets.firstMatch
        XCTAssertTrue(panel.buttons["Save"].waitForExistence(timeout: 5))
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
