// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    func testClickingSplitPaneSendsTypingOnlyToThatPane() throws {
        let app = try clickFixture()
        let panes = app.windows["Accessibility fixture"].textViews
        let left = panes.element(boundBy: 0)
        let right = panes.element(boundBy: 1)
        XCTAssertLessThan(left.frame.maxX, right.frame.minX)
        left.centerPoint.click()
        try app.submit("left").verify(replies: ["left"], from: left)
        try app.verify(replies: [], from: right)
        right.centerPoint.click()
        try app.submit("right").verify(replies: ["right"], from: right)
        try app.verify(replies: ["left"], from: left)
        let origin = left.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        origin.withOffset(CGVector(dx: -7, dy: 0)).click()
        try app.submit("margin").verify(replies: ["left", "margin"], from: left)
        try app.verify(replies: ["right"], from: right)
        try dragFocusMarker(in: app, left: left, right: right)
    }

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
        try app.submit("resize").verify(replies: ["left", "margin", "resize"], from: left)
        try app.verify(replies: ["right"], from: right)
    }

    private func clickFixture(_ script: String? = nil) throws -> XCUIApplication {
        let board = privatePasteboard()
        let app = try launchFixture(script: script, clipboard: board)
        app.splitWindow()
        return app
    }

    func testClickingSplitPaneWhileAboutIsKey() throws {
        let app = try clickFixture(mouseTrackingShell)
        let panes = app.windows["Accessibility fixture"].textViews
        let left = panes.element(boundBy: 0)
        let right = panes.element(boundBy: 1)
        let tracking = panes.matching(NSPredicate(format: "value CONTAINS %@", "tracking"))
        tracking.element(boundBy: 1).appeared()
        try app.focusOtherPane().submit("left").verify(replies: ["left"], from: left)
        let frame = right.frame
        let about = app.openAboutPanel()
        XCTAssertEqual(right.frame, frame)
        XCTAssertLessThan(left.frame.maxX, right.frame.minX)
        let target = right.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.9))
        XCTAssertTrue(frame.contains(target.screenPoint))
        XCTAssertFalse(about.frame.contains(target.screenPoint))
        target.click()
        try app.submit("right").verify(replies: ["right"], from: right)
        // A partial mouse report to the previous pane would remain hidden until its next line.
        try app.focusOtherPane().submit("end").verify(replies: ["left", "end"], from: left)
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
