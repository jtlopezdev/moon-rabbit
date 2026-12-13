// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

extension TerminalAccessibilityAuditTests {
    @MainActor
    private func launchFileLink() throws -> (app: XCUIApplication, name: String) {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("link-\(UUID().uuidString).txt")
        try Data().write(to: file, options: .withoutOverwriting)
        addTeardownBlock { try FileManager.default.removeItem(at: file) }
        let directory = file.deletingLastPathComponent().path.replacingOccurrences(
            of: "'", with: "'\\''")
        let name = file.lastPathComponent
        let script = #"""
            cd -- '\#(directory)' || exit 1
            printf '\033]0;Accessibility fixture\007./%s\nfixture ready\n' '\#(name)'
            IFS= read -r command && printf 'fixture received <%s>\n' "$command"
            IFS= read -r finish
            """#
        return (try launchFixture(script: script), name)
    }

    @MainActor
    func testReturnCancelsOpeningALocalFile() throws {
        let (app, name) = try launchFileLink()
        expectTerminalOutput("./" + name, in: app)
        let origin = app.textViews.element.coordinate(withNormalizedOffset: .zero)
        let link = origin.withOffset(CGVector(dx: 36, dy: 9))
        XCUIElement.perform(withKeyModifiers: .command) { link.click() }
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        XCTAssertTrue(sheet.staticTexts["Open this local file?"].exists)
        let destination = NSPredicate(format: "value CONTAINS %@", name)
        XCTAssertTrue(sheet.staticTexts.matching(destination).firstMatch.exists)
        XCTAssertTrue(sheet.buttons["Cancel"].isEnabled)
        XCTAssertTrue(sheet.buttons["Open File"].isEnabled)
        try audit(app, for: [.action, .elementDetection, .hitRegion])
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["File open requested"].exists)
        app.typeText("resumed\n")
        expectTerminalOutput("fixture received <resumed>", in: app)
        XCTAssertFalse(app.staticTexts["File open requested"].exists)
        try audit(app)
        confirmFileLink(link, name: name, in: app)
    }

    @MainActor
    private func confirmFileLink(_ link: XCUICoordinate, name: String, in app: XCUIApplication) {
        XCUIElement.perform(withKeyModifiers: .command) { link.click() }
        let open = app.sheets.firstMatch.buttons["Open File"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.click()
        XCTAssertTrue(app.staticTexts["File open requested"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[name].exists)
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.staticTexts["File open requested"].waitForNonExistence(timeout: 5))
    }
}
