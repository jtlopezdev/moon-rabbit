// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    @MainActor
    func testClickingSplitPaneSendsTypingOnlyToThatPane() throws {
        let app = try clickFixture()
        let panes = app.windows["Accessibility fixture"].textViews
        let left = panes.element(boundBy: 0)
        let right = panes.element(boundBy: 1)
        XCTAssertLessThan(left.frame.maxX, right.frame.minX)
        left.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        app.typeText("left\n")
        expectTerminalOutput("fixture received left", in: app)
        try expectReplies(["left"], in: left)
        try expectReplies([], in: right)
        right.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        app.typeText("right\n")
        expectTerminalOutput("fixture received right", in: app)
        try expectReplies(["right"], in: right)
        try expectReplies(["left"], in: left)
        let origin = left.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        origin.withOffset(CGVector(dx: -7, dy: 0)).click()
        app.typeText("margin\n")
        expectTerminalOutput("fixture received margin", in: app)
        try expectReplies(["left", "margin"], in: left)
        try expectReplies(["right"], in: right)
        try dragFocusMarker(in: app, left: left, right: right)
    }

    @MainActor
    private func dragFocusMarker(in app: XCUIApplication, left: XCUIElement, right: XCUIElement)
        throws
    {
        let leading = left.frame
        let trailing = right.frame
        let edge = left.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
        let gap = trailing.minX - leading.maxX
        let marker = edge.withOffset(CGVector(dx: gap / 2, dy: 0))
        marker.click(forDuration: 0.1, thenDragTo: marker.withOffset(CGVector(dx: 32, dy: 0)))
        XCTAssertGreaterThan(left.frame.width, leading.width)
        XCTAssertLessThan(right.frame.width, trailing.width)
        app.typeText("resize\n")
        expectTerminalOutput("fixture received resize", in: app)
        try expectReplies(["left", "margin", "resize"], in: left)
        try expectReplies(["right"], in: right)
    }

    @MainActor
    private func clickFixture(_ script: String? = nil) throws -> XCUIApplication {
        let board = NSPasteboard.withUniqueName()
        addTeardownBlock { @MainActor in board.releaseGlobally() }
        let app = try launchFixture(script: script, clipboardName: board.name.rawValue)
        splitWindow(app)
        return app
    }

    @MainActor
    func testClickingSplitPaneWhileAboutIsKey() throws {
        let app = try clickFixture(mouseTrackingShell)
        let panes = app.windows["Accessibility fixture"].textViews
        let left = panes.element(boundBy: 0)
        let right = panes.element(boundBy: 1)
        let tracking = panes.matching(NSPredicate(format: "value CONTAINS %@", "tracking"))
        XCTAssertTrue(tracking.element(boundBy: 1).waitForExistence(timeout: 5))
        app.typeKey("o", modifierFlags: [.command, .shift])
        app.typeText("left\n")
        expectTerminalOutput("fixture received left", in: app)
        try expectReplies(["left"], in: left)
        let frame = right.frame
        let about = openAboutPanel(in: app)
        XCTAssertEqual(right.frame, frame)
        XCTAssertLessThan(left.frame.maxX, right.frame.minX)
        let target = right.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.9))
        XCTAssertTrue(frame.contains(target.screenPoint))
        XCTAssertFalse(about.frame.contains(target.screenPoint))
        target.click()
        app.typeText("right\n")
        expectTerminalOutput("fixture received right", in: app)
        try expectReplies(["right"], in: right)
        // A partial mouse report to the previous pane would remain hidden until its next line.
        app.typeKey("o", modifierFlags: [.command, .shift])
        app.typeText("end\n")
        expectTerminalOutput("fixture received end", in: app)
        try expectReplies(["left", "end"], in: left)
    }
}

private let mouseTrackingShell = #"""
    /bin/stty -echo || exit 1
    printf '\033[?1002h\033[?1006h\033]0;Accessibility fixture\007tracking\n'
    while IFS= read -r command; do
        case "$command" in
            left|right|end) printf 'fixture received %s\n' "$command" ;;
            *) printf 'fixture received unexpected input\n' ;;
        esac
    done
    """#
