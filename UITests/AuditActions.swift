// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

@MainActor
extension XCUIApplication {
    // Each action completes before Swift resolves the next element query.
    // Deliver even identical consecutive keys and text fragments separately.
    @discardableResult func focusOtherPane() -> Self { press("o", [.command, .shift]) }
    @discardableResult func jumpToNextNeedsInput() -> Self { press("u", [.command, .shift]) }
    @discardableResult func keepVisibleText() -> Self { press("k", [.command, .shift]) }
    @discardableResult func askAboutSelection() -> Self { press("a", [.command, .shift]) }
    @discardableResult func switchSharingFocus() -> Self { press("a", [.command, .option]) }
    @discardableResult func selectAll() -> Self { press("a", .command) }
    @discardableResult func find() -> Self { press("f", .command) }
    @discardableResult func close() -> Self { press("w", .command) }
    @discardableResult func newTab() -> Self { press("t", .command) }
    @discardableResult func copySelection() -> Self { press("c", .command) }

    @discardableResult
    func press(_ key: XCUIKeyboardKey, _ flags: XCUIElement.KeyModifierFlags = []) -> Self {
        typeKey(key, modifierFlags: flags)
        return self
    }

    @discardableResult
    func press(_ key: String, _ flags: XCUIElement.KeyModifierFlags = []) -> Self {
        typeKey(key, modifierFlags: flags)
        return self
    }

    @discardableResult
    func tabForward(_ count: Int) -> Self {
        for _ in 0..<count { press(.tab) }
        return self
    }

    @discardableResult
    func type(_ text: String) -> Self {
        typeText(text)
        return self
    }

    @discardableResult
    func clickOn(_ element: XCUIElement) -> Self {
        element.click()
        return self
    }

    @discardableResult
    func shown(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) -> Self {
        element.appeared(file: file, line: line)
        return self
    }

    @discardableResult
    func gone(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) -> Self {
        XCTAssertTrue(element.waitForNonExistence(timeout: 5), file: file, line: line)
        return self
    }

    @discardableResult
    func expectValue(
        _ element: XCUIElement, _ text: String, file: StaticString = #filePath, line: UInt = #line
    ) -> Self {
        XCTAssertEqual(element.value as? String, text, file: file, line: line)
        return self
    }

    @discardableResult
    func output(_ text: String, file: StaticString = #filePath, line: UInt = #line) -> Self {
        let output = NSPredicate(format: "value CONTAINS %@", text)
        let match = textViews.matching(output).firstMatch
        XCTAssertTrue(
            match.exists || match.waitForExistence(timeout: 5),
            "Expected terminal output: \(text)", file: file, line: line)
        return self
    }

    @discardableResult
    func submit(
        _ command: String, expecting reply: String? = nil,
        file: StaticString = #filePath, line: UInt = #line
    ) -> Self {
        typeText(command + "\n")
        return output("fixture received " + (reply ?? command), file: file, line: line)
    }

    func verify(
        replies: [String], from pane: XCUIElement? = nil,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let text = try XCTUnwrap(
            (pane ?? textViews.element).value as? String, file: file, line: line)
        let responses = text.components(separatedBy: "\n").filter {
            $0.hasPrefix("fixture received ")
        }
        XCTAssertEqual(responses, replies.map { "fixture received " + $0 }, file: file, line: line)
    }
}

@MainActor
extension XCUIElement {
    var centerPoint: XCUICoordinate {
        coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    }

    func choose(_ command: String) {
        click()
        menuItems[command].click()
    }

    @discardableResult
    func appeared(file: StaticString = #filePath, line: UInt = #line) -> Self {
        XCTAssertTrue(waitForExistence(timeout: 5), file: file, line: line)
        return self
    }
}

@MainActor
extension XCUIApplication {
    @discardableResult
    func openAboutPanel() -> XCUIElement {
        menuBars.menuBarItems.element(boundBy: 1).choose("About Moon Rabbit")
        let about = dialogs.firstMatch.appeared()
        about.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).click()
        return about
    }

    func expectCenteredTitle(_ value: String) {
        let window = windows.firstMatch
        let titles = window.staticTexts.matching(NSPredicate(format: "value == %@", value))
        titles.firstMatch.appeared()
        XCTAssertEqual(window.title, value)
        XCTAssertEqual(titles.count, 1)
        XCTAssertEqual(titles.element.frame.midX, window.frame.midX, accuracy: 1)
    }

    func splitWindow() {
        press("d", .command).textViews.element(boundBy: 1).appeared()
        XCTAssertEqual(textViews.count, 2)
    }

    func openFind() -> XCUIElement {
        find().searchFields["Find in Terminal"].appeared()
    }

    func openPanePicker() -> XCUIElement {
        press("p", [.command, .shift]).searchFields["Search panes"].appeared()
    }

    func selectSharedText(_ value: String) {
        let field = openFind()
        selectAll().type(value).expectValue(field, value)
        press(.escape).gone(field)
    }
}
