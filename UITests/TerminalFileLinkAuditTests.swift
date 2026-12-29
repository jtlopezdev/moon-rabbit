// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

private let fileAlertLabels: SheetLabels = {
    let labels: Set<String> = [
        "Open this local file?", "Resolved using the shell’s current folder.",
    ]
    return SheetLabels(macOS27: labels, tahoe: labels)
}()

extension TerminalAccessibilityAuditTests {
    @MainActor
    private func launchFileLink(longPath: Bool = false) throws -> (XCUIApplication, URL) {
        let folder = try makeFileFolder(longPath: longPath)
        let file = folder.appendingPathComponent("link-\(UUID().uuidString).txt")
        try Data().write(to: file, options: .withoutOverwriting)
        let directory = folder.path.replacingOccurrences(
            of: "'", with: "'\\''")
        let name = file.lastPathComponent
        let script = #"""
            cd -- '\#(directory)' || exit 1
            printf '\033]0;Accessibility fixture\007./%s\nfixture ready\n' '\#(name)'
            while IFS= read -r command; do printf 'fixture received <%s>\n' "$command"; done
            """#
        return (try launchFixture(script: script), file.resolvingSymlinksInPath())
    }

    @MainActor
    private func makeFileFolder(longPath: Bool) throws -> URL {
        let base = try temporaryFolder()
        guard longPath else { return base }
        let part = String(repeating: "W", count: 180)
        let deep = base.appendingPathComponent(part).appendingPathComponent(part)
        try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
        return deep
    }

    @MainActor
    private func presentFileLink(_ name: String, in app: XCUIApplication) -> XCUICoordinate {
        expectTerminalOutput("./" + name, in: app)
        let origin = app.textViews.element.coordinate(withNormalizedOffset: .zero)
        let link = origin.withOffset(CGVector(dx: 36, dy: 9))
        XCUIElement.perform(withKeyModifiers: .command) { link.click() }
        XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 5))
        return link
    }

    @MainActor
    func testEscapeAndReturnCancelOpeningALocalFile() throws {
        let (app, file) = try launchFileLink()
        _ = presentFileLink(file.lastPathComponent, in: app)
        let sheet = app.sheets.firstMatch
        expectFileDetails(file.path, in: sheet)
        try auditSheet(sheet, in: app, verifying: fileAlertLabels)
        try cancelFileLink(with: .escape, in: app)
        try expectReplies(["<escaped>"], in: app.textViews.element)

        let link = presentFileLink(file.lastPathComponent, in: app)
        expectFileDetails(file.path, in: sheet)
        try cancelFileLink(in: app)
        try expectReplies(["<escaped>", "<resumed>"], in: app.textViews.element)
        confirmFileLink(link, name: file.lastPathComponent, in: app)
    }

    @MainActor
    func testScrollAndCancelALongFileDestinationFromTheKeyboard() throws {
        let (app, file) = try launchFileLink(longPath: true)
        _ = presentFileLink(file.lastPathComponent, in: app)
        let sheet = app.sheets.firstMatch
        let path = sheet.textViews["File path"]
        XCTAssertTrue(path.exists)
        XCTAssertEqual(path.value as? String, file.path)
        let clip = sheet.scrollViews.containing(.textView, identifier: "File path").element
        XCTAssertGreaterThan(path.frame.height, clip.frame.height + 1)
        XCTAssertTrue(sheet.frame.contains(clip.frame))
        XCTAssertGreaterThanOrEqual(path.frame.minX, clip.frame.minX - 1)
        XCTAssertLessThanOrEqual(path.frame.maxX, clip.frame.maxX + 1)
        try auditSheet(sheet, in: app, verifying: fileAlertLabels)
        // The sheet gives its read-only text view initial keyboard focus.
        app.typeKey(.upArrow, modifierFlags: .command)
        XCTAssertTrue(path.wait(for: \.frame.minY, toEqual: clip.frame.minY, timeout: 5))
        app.typeKey(.downArrow, modifierFlags: .command)
        XCTAssertTrue(path.wait(for: \.frame.maxY, toEqual: clip.frame.maxY, timeout: 5))
        app.typeKey(.upArrow, modifierFlags: .command)
        XCTAssertTrue(path.wait(for: \.frame.minY, toEqual: clip.frame.minY, timeout: 5))
        XCTAssertEqual(path.value as? String, file.path)
        try cancelFileLink(in: app)
        try expectReplies(["<resumed>"], in: app.textViews.element)
    }

    @MainActor
    private func cancelFileLink(with key: XCUIKeyboardKey = .return, in app: XCUIApplication) throws
    {
        let sheet = app.sheets.firstMatch
        app.typeKey(key, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["File open requested"].exists)
        let reply = key == .escape ? "escaped" : "resumed"
        app.typeText("\(reply)\n")
        expectTerminalOutput("fixture received <\(reply)>", in: app)
        XCTAssertFalse(app.staticTexts["File open requested"].exists)
        try audit(app)
    }

    @MainActor
    private func expectFileDetails(_ destination: String, in sheet: XCUIElement) {
        XCTAssertTrue(sheet.staticTexts["Open this local file?"].exists)
        let path = sheet.staticTexts.matching(NSPredicate(format: "value == %@", destination))
            .element
        XCTAssertTrue(path.exists)
        XCTAssertFalse(path.frame.isEmpty)
        XCTAssertTrue(sheet.frame.contains(path.frame))
        for button in [sheet.buttons["Cancel"], sheet.buttons["Open File"]] {
            XCTAssertTrue(button.isEnabled)
            XCTAssertLessThanOrEqual(path.frame.maxY, button.frame.minY)
        }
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
