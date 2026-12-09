// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

final class TerminalAccessibilityAuditTests: XCTestCase {
    @MainActor
    func testTerminalWindow() throws {
        let app = try launchFixture()
        expectTerminalOutput("review target 314159", in: app)
        try app.performAccessibilityAudit()
    }

    @MainActor
    func testSplitTerminalWindow() throws {
        let app = try launchFixture()
        splitWindow(app)
        try app.performAccessibilityAudit()
    }

    @MainActor
    func testFindFeedbackInSplitWindow() throws {
        let app = try launchFixture()
        splitWindow(app)
        narrowWindow(app.windows["Accessibility fixture"])
        app.typeKey("f", modifierFlags: .command)
        let search = app.searchFields["Find in Terminal"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        let leftPane = app.textViews.firstMatch
        XCTAssertLessThan(leftPane.frame.maxX, search.frame.minX)
        app.typeKey("z", modifierFlags: [])
        XCTAssertEqual(search.value as? String, "z")
        XCTAssertTrue(app.staticTexts["No matches"].waitForExistence(timeout: 5))
        // A stock NSSearchField also trips the hierarchy audit while its field editor is active.
        try app.performAccessibilityAudit(for: .all.subtracting(.parentChild))
        app.typeKey("o", modifierFlags: [.command, .shift])
        app.typeText("audit-focus\n")
        expectTerminalOutput("fixture received audit-focus", in: app)
        XCTAssertTrue((leftPane.value as? String)?.contains("fixture received audit-focus") == true)
        XCTAssertTrue(search.exists)
        XCTAssertEqual(search.value as? String, "z")
        try app.performAccessibilityAudit()
    }

    @MainActor
    func testTabWithNeedsInputBadge() throws {
        let app = try launchFixture()
        app.typeText("blocked\n")
        expectTerminalOutput("input requested", in: app)
        app.typeKey("t", modifierFlags: .command)
        let tabs = app.tabGroups.firstMatch.tabs
        let waitingTab = tabs.containing(.image, identifier: "Needs Input").firstMatch
        XCTAssertTrue(waitingTab.waitForExistence(timeout: 5))
        XCTAssertEqual(tabs.count, 2)
        XCTAssertEqual((waitingTab.value as? NSNumber)?.boolValue, false)
        XCTAssertEqual((tabs.element(boundBy: 1).value as? NSNumber)?.boolValue, true)
        try app.performAccessibilityAudit()
    }

    @MainActor
    private func launchFixture() throws -> XCUIApplication {
        continueAfterFailure = false
        let products = Bundle.main.bundleURL.deletingLastPathComponent()
        let fixtureURL = products.appendingPathComponent("Moon Rabbit Accessibility.app")
        let fixture = try XCTUnwrap(
            Bundle(url: fixtureURL), "Build the MoonRabbitAccessibility scheme.")
        XCTAssertEqual(fixture.bundleIdentifier, "local.moonrabbit.accessibility")
        let app = XCUIApplication(url: fixtureURL)
        addTeardownBlock { @MainActor in app.terminate() }
        app.launchArguments = [
            "-terminalWorkspace", "", "-terminalTheme", "moonRabbit",
            "-ApplePersistenceIgnoreState", "YES",
        ]
        app.launch()
        XCTAssertTrue(app.windows["Accessibility fixture"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func splitWindow(_ app: XCUIApplication) {
        app.typeKey("d", modifierFlags: .command)
        XCTAssertTrue(app.textViews.element(boundBy: 1).waitForExistence(timeout: 5))
        XCTAssertEqual(app.textViews.count, 2)
    }

    @MainActor
    private func narrowWindow(_ window: XCUIElement) {
        let edge = window.coordinate(withNormalizedOffset: CGVector(dx: 0.998, dy: 0.5))
        let target = window.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        edge.click(forDuration: 0.1, thenDragTo: target)
        XCTAssertLessThanOrEqual(window.frame.width, 270)
    }

    @MainActor
    private func expectTerminalOutput(_ text: String, in app: XCUIApplication) {
        let output = NSPredicate(format: "value CONTAINS %@", text)
        XCTAssertTrue(app.textViews.matching(output).firstMatch.waitForExistence(timeout: 5))
    }
}
