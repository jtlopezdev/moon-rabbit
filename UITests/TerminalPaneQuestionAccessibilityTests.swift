// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

extension TerminalAccessibilityAuditTests {
    @MainActor
    func testSwitchPaneReadsTheFullQuestionFromTheKeyboard() throws {
        let app = try launchFixture()
        app.typeText("long-question\n")
        expectTerminalOutput("input requested", in: app)
        splitWindow(app)
        app.typeKey("p", modifierFlags: [.command, .shift])
        let search = app.searchFields["Search panes"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        app.typeText("Left pane")
        XCTAssertTrue(app.buttons["Read Question…"].isEnabled)
        app.typeKey(.leftArrow, modifierFlags: [.option, .shift])

        app.typeKey("i", modifierFlags: .command)
        let question = app.textViews["Full question"]
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        XCTAssertEqual(question.value as? String, accessibilityLongQuestion)
        try verifyKeyboardScrolling(in: app)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(question.waitForNonExistence(timeout: 5))
        app.typeText("pane")
        XCTAssertEqual(search.value as? String, "Left pane")

        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
        app.typeText("idle\n")
        expectTerminalOutput("input acknowledged", in: app)
    }

    @MainActor
    func testFullQuestionReaderAccessibility() throws {
        let app = try launchFixture(pickerOnly: true)
        let read = app.buttons["Read Question…"]
        XCTAssertTrue(read.waitForExistence(timeout: 5))
        read.click()
        let question = app.textViews["Full question"]
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        XCTAssertEqual(question.value as? String, "Keep the old API field?")
        XCTAssertFalse(app.searchFields["Search panes"].exists)
        try audit(app)
    }

    @MainActor
    private func verifyKeyboardScrolling(in app: XCUIApplication) throws {
        let reader = app.dialogs["Full Question"]
        let scroller = reader.scrollBars.firstMatch
        let initialPosition = try XCTUnwrap((scroller.value as? NSNumber)?.doubleValue)
        app.typeKey(.pageDown, modifierFlags: [])
        let scrolled = NSPredicate(format: "value > %@", NSNumber(value: initialPosition))
        let expectation = XCTNSPredicateExpectation(predicate: scrolled, object: scroller)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
    }
}
