// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@MainActor
final class TerminalAccessibilityAuditTests: XCTestCase {
    func testTerminalWindowBeforeAndAfterSplit() throws {
        let app = try launchFixture().output("review target 314159")
        app.expectCenteredTitle("Accessibility fixture")
        try audit(app)

        app.splitWindow()
        try audit(app)

        narrowWindow(app.windows["Accessibility fixture"])
        let search = app.openFind()
        let leftPane = app.textViews.firstMatch
        XCTAssertLessThan(leftPane.frame.maxX, search.frame.minX)
        app.press("z").expectValue(search, "z").staticTexts["No matches"].appeared()
        // AppKit exposes a transient field editor. Audit the complete tree after it resigns.
        try audit(app, for: .all.subtracting([.parentChild, .sufficientElementDescription]))
        app.focusOtherPane().submit("audit-focus")
        XCTAssertTrue((leftPane.value as? String)?.contains("fixture received audit-focus") == true)
        XCTAssertTrue(search.exists)
        XCTAssertEqual(search.value as? String, "z")
        try audit(app)
    }

    func testJumpToWaitingTerminalFromFind() throws {
        let app = try launchBlockedTerminal()
        let search = app.openFind()
        app.type("q").expectValue(search, "q")
        app.jumpToNextNeedsInput().type("x").expectValue(search, "q")
        app.press(.return).output("received exactly one x")
        app.expectCenteredTitle("Accessibility fixture – Needs Input")
        try audit(app)
    }

    func testTabWithNeedsInputBadge() throws {
        let app = try launchBlockedTerminal()
        let tabs = app.newTab().tabGroups.firstMatch.tabs
        let waitingTab = tabs.containing(.image, identifier: "Needs Input").firstMatch.appeared()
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
        app.splitWindow()
        let first = tabs.element(boundBy: 0)
        first.images["Needs Input · Left pane"].appeared()
        app.type("blocked\n").shown(first.images["Needs Input · Both panes"])
        app.type("idle\n").shown(first.images["Needs Input · Left pane"])
        XCTAssertEqual(first.images.count, 1)
        try audit(app)
    }

    func testTerminalCommandsWithTheAboutPanelKey() throws {
        let app = try launchFixture()
        let terminal = app.windows["Accessibility fixture"]
        let about = app.openAboutPanel()
        app.close().gone(about)
        XCTAssertTrue(terminal.exists)

        app.type("blocked\n").output("input requested")
        app.openAboutPanel()
        app.jumpToNextNeedsInput().type("x\n").output("received exactly one x")

        // Acknowledge the request before resolving the original window title again.
        app.type("idle\n").output("input acknowledged")
        app.openAboutPanel()
        app.find().shown(terminal.searchFields["Find in Terminal"])
    }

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

    private func systemFullScreenButtonFrames(in app: XCUIApplication) -> [CGRect] {
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26 else { return [] }
        // The app-wide audit also visits the terminal behind a kept reader.
        return app.windows.buttons.matching(identifier: "_XCUI:FullScreenWindow")
            .allElementsBoundByIndex.map { $0.frame }
    }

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
    func testMixedFileDrag() throws {
        let app = try launchFixture(.mixedDrag)
        let terminal = app.textViews.firstMatch
        let source = app.output("fixture ready").groups["Mixed drag source"].appeared()
        source.centerPoint.click(forDuration: 0.2, thenDragTo: terminal.centerPoint)
        app.output("Promised.png").press(.return).output("received Promised.png,ls")
    }

    func testSwitchPaneRestoresFocusOnEscapeAndRoutesReturnToTheExactPane() throws {
        let app = try launchBlockedTerminal()
        app.splitWindow()
        try cancelPickerFromTerminal(in: app)
        cancelPickerFromFind(in: app)
        app.press("n", .command)

        let search = app.openPanePicker()
        XCTAssertTrue(app.staticTexts["Needs Input"].exists)
        app.type("Left pane").expectValue(search, "Left pane").press(.return).gone(search)
        try app.submit("picker-routing").verify(
            replies: ["picker-routing"], from: app.textViews.firstMatch)
        try app.verify(replies: ["picker-cancel"], from: app.textViews.element(boundBy: 1))
    }

    private func cancelPickerFromTerminal(in app: XCUIApplication) throws {
        let search = app.openPanePicker()
        app.typeText("no matching pane")
        XCTAssertTrue(app.staticTexts["No matching panes"].exists)
        app.press(.escape).gone(search)
        try app.submit("picker-cancel").verify(
            replies: ["picker-cancel"], from: app.textViews.element(boundBy: 1))
        try app.verify(replies: [], from: app.textViews.firstMatch)
    }

    func testSwitchPaneAccessibility() throws {
        let app = try launchFixture(.picker)
        app.searchFields["Search panes"].appeared()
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

    private func cancelPickerFromFind(in app: XCUIApplication) {
        let find = app.openFind()
        app.typeText("31415")
        let search = app.openPanePicker()
        app.press(.escape).gone(search)
        app.type("9").expectValue(find, "314159").press(.escape).gone(find)
    }
}
