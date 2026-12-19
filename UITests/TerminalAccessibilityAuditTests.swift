// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

final class TerminalAccessibilityAuditTests: XCTestCase {
    @MainActor
    func testTerminalWindow() throws {
        let app = try launchFixture()
        expectTerminalOutput("review target 314159", in: app)
        expectCenteredTitle("Accessibility fixture", in: app)
        try audit(app)
    }

    @MainActor
    func testSplitTerminalWindow() throws {
        let app = try launchFixture()
        splitWindow(app)
        try audit(app)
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
        // AppKit exposes a transient field editor. Audit the complete tree after it resigns.
        try audit(app, for: .all.subtracting([.parentChild, .sufficientElementDescription]))
        app.typeKey("o", modifierFlags: [.command, .shift])
        app.typeText("audit-focus\n")
        expectTerminalOutput("fixture received audit-focus", in: app)
        XCTAssertTrue((leftPane.value as? String)?.contains("fixture received audit-focus") == true)
        XCTAssertTrue(search.exists)
        XCTAssertEqual(search.value as? String, "z")
        try audit(app)
    }

    @MainActor
    func testJumpToWaitingTerminalFromFind() throws {
        let app = try launchFixture()
        app.typeText("blocked\n")
        expectTerminalOutput("input requested", in: app)
        app.typeKey("f", modifierFlags: .command)
        let search = app.searchFields["Find in Terminal"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        app.typeText("q")
        XCTAssertEqual(search.value as? String, "q")
        app.typeKey("u", modifierFlags: [.command, .shift])
        app.typeText("x")
        XCTAssertEqual(search.value as? String, "q")
        app.typeKey(.return, modifierFlags: [])
        expectTerminalOutput("received exactly one x", in: app)
        expectCenteredTitle("Accessibility fixture – Needs Input", in: app)
        try audit(app)
    }

    @MainActor
    func testJumpToWaitingTerminalFromAboutPanel() throws {
        let app = try launchFixture()
        app.typeText("blocked\n")
        expectTerminalOutput("input requested", in: app)
        _ = openAboutPanel(in: app)
        app.typeKey("u", modifierFlags: [.command, .shift])
        app.typeText("x\n")
        expectTerminalOutput("received exactly one x", in: app)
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
        // A previous test can leave the pointer where AppKit opens the new tab strip.
        // Audit the keyboard state with the pointer inside the terminal.
        app.textViews.firstMatch.hover()
        let helpTag = app.descendants(matching: .helpTag).firstMatch
        XCTAssertTrue(helpTag.waitForNonExistence(timeout: 3))
        try audit(app)

        waitingTab.click()
        splitWindow(app)
        let first = tabs.element(boundBy: 0)
        XCTAssertTrue(first.images["Needs Input · Left pane"].waitForExistence(timeout: 5))
        app.typeText("blocked\n")
        XCTAssertTrue(first.images["Needs Input · Both panes"].waitForExistence(timeout: 5))
        app.typeText("idle\n")
        XCTAssertTrue(first.images["Needs Input · Left pane"].waitForExistence(timeout: 5))
        XCTAssertEqual(first.images.count, 1)
        try audit(app)
    }

    @MainActor
    func testTerminalCommandsWithTheAboutPanelKey() throws {
        let app = try launchFixture()
        let terminal = app.windows["Accessibility fixture"]
        let about = openAboutPanel(in: app)
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(about.waitForNonExistence(timeout: 5))
        XCTAssertTrue(terminal.exists)

        _ = openAboutPanel(in: app)
        app.typeKey("f", modifierFlags: .command)
        XCTAssertTrue(terminal.searchFields["Find in Terminal"].waitForExistence(timeout: 5))
    }

    @MainActor
    func audit(_ app: XCUIApplication, for types: XCUIAccessibilityAuditType = .all) throws {
        let fullScreenFrames = systemFullScreenButtonFrames(in: app)
        continueAfterFailure = true
        defer { continueAfterFailure = false }
        try app.performAccessibilityAudit(for: types) { issue in
            if self.isSystemAuditIssue(issue, fullScreenFrames: fullScreenFrames) {
                print("AppKit system element reported: \(issue.compactDescription)")
                return true
            }
            print("\(issue.compactDescription) \(issue.detailedDescription)")
            if let element = issue.element, element.exists { print(element.debugDescription) }
            return false
        }
    }

    @MainActor
    private func systemFullScreenButtonFrames(in app: XCUIApplication) -> [CGRect] {
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26 else { return [] }
        // The app-wide audit also visits the terminal behind a kept reader.
        return app.windows.buttons.matching(identifier: "_XCUI:FullScreenWindow")
            .allElementsBoundByIndex.map { $0.frame }
    }

    @MainActor
    private func isSystemAuditIssue(
        _ issue: XCUIAccessibilityAuditIssue, fullScreenFrames: [CGRect]
    ) -> Bool {
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26,
            let element = issue.element, element.exists, element.label.isEmpty
        else { return false }
        if issue.auditType == .sufficientElementDescription, element.elementType == .touchBar {
            return element.children(matching: .any).count == 0
        }
        guard issue.auditType == .parentChild, element.elementType == .group else { return false }
        let frame = element.frame
        return !frame.isEmpty && fullScreenFrames.contains { $0.contains(frame) }
    }
}

extension TerminalAccessibilityAuditTests {
    @MainActor
    func testMixedFileDrag() throws {
        let app = try launchFixture(.mixedDrag)
        let terminal = app.textViews.firstMatch
        expectTerminalOutput("fixture ready", in: app)
        let source = app.groups["Mixed drag source"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        let start = source.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = terminal.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.click(forDuration: 0.2, thenDragTo: end)
        expectTerminalOutput("Promised.png", in: app)
        app.typeKey(.return, modifierFlags: [])
        expectTerminalOutput("received Promised.png,ls", in: app)
    }

    @MainActor
    func testSwitchPaneSearchMovesKeyboardFocusToExactPane() throws {
        let app = try launchFixture()
        app.typeText("blocked\n")
        expectTerminalOutput("input requested", in: app)
        splitWindow(app)
        app.typeKey("n", modifierFlags: .command)

        app.typeKey("p", modifierFlags: [.command, .shift])
        let search = app.searchFields["Search panes"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Needs Input"].exists)
        app.typeText("Left pane")
        XCTAssertEqual(search.value as? String, "Left pane")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
        app.typeText("picker-routing\n")
        expectTerminalOutput("fixture received picker-routing", in: app)
        let leftPane = app.textViews.firstMatch
        XCTAssertTrue(
            (leftPane.value as? String)?.contains("fixture received picker-routing") == true)
    }

    @MainActor
    func testSwitchPaneEscapeReturnsToInvokingPane() throws {
        let app = try launchFixture()
        splitWindow(app)
        app.typeKey("p", modifierFlags: [.command, .shift])
        let search = app.searchFields["Search panes"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        app.typeText("no matching pane")
        XCTAssertTrue(app.staticTexts["No matching panes"].exists)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
        app.typeText("picker-cancel\n")
        expectTerminalOutput("fixture received picker-cancel", in: app)
        let rightPane = app.textViews.element(boundBy: 1)
        XCTAssertTrue(
            (rightPane.value as? String)?.contains("fixture received picker-cancel") == true)
    }

    @MainActor
    func testSwitchPaneAccessibility() throws {
        let app = try launchFixture(.picker)
        XCTAssertTrue(app.searchFields["Search panes"].waitForExistence(timeout: 5))
        let rows = app.tables["Terminal panes"].tableRows
        XCTAssertEqual(rows.count, 2)
        let left = rows.element(boundBy: 0).staticTexts
        let right = rows.element(boundBy: 1).staticTexts
        XCTAssertTrue(left["Agent review"].exists && right["Agent review"].exists)
        XCTAssertTrue(left["Left pane"].exists && right["Right pane"].exists)
        XCTAssertTrue(left["Needs Input"].exists && right["Result Ready"].exists)
        XCTAssertTrue(left["~/worktrees/review/moon-rabbit"].exists)
        XCTAssertTrue(right["~/worktrees/changes/moon-rabbit"].exists)
        try audit(app)
    }

    @MainActor
    func testSwitchPaneEscapeReturnsToFindField() throws {
        let app = try launchFixture()
        app.typeKey("f", modifierFlags: .command)
        let find = app.searchFields["Find in Terminal"]
        XCTAssertTrue(find.waitForExistence(timeout: 5))
        app.typeText("31415")
        app.typeKey("p", modifierFlags: [.command, .shift])
        let search = app.searchFields["Search panes"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
        app.typeText("9")
        XCTAssertEqual(find.value as? String, "314159")
    }
}
