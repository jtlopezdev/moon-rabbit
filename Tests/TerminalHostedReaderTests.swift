// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

extension TerminalHostedAccessibilityTests {
    @Test
    func hostedKeptSelectionWrap() throws {
        let reader = KeptTextFixture("314159", visible: false, title: "Kept Selection")
        defer { reader.close() }
        let panel = try PreparedWindow(reader.window)
        defer { panel.host.close() }
        let board = reader.board
        try #require(board.setString("sentinel", forType: .string))
        let before = board.changeCount
        let wrap = panel.host.byRole(.checkBox, name: "Wrap lines")
        let text = try panel.host.textArea("Kept selection")
        try #require(try wrap.read().checkState == .on)
        try wrap.exactlyOne().press(requiringCenterHit: true)
        try #require(try wrap.read().checkState == .off)
        let content = try #require(reader.window.contentView)
        let button = try #require(alertButton("Wrap lines", in: content))
        try panel.verify(
            .init("l", keyCode: 37, modifiers: [.command, .option], characters: "¬"), button: button
        ) { try wrap.read().checkState == .on }
        #expect(try text.isFocused)
        #expect(try panel.host.textArea("Kept selection").atLookup.value == "314159")
        #expect(board.changeCount == before)
    }

    @Test
    func hostedKeptSearchAndCopy() throws {
        let value = "review 🐇 target 314159"
        let reader = KeptTextFixture(value, visible: false)
        defer { reader.close() }
        let panel = try PreparedWindow(reader.window)
        defer { panel.host.close() }
        let host = panel.host
        let text = try host.textArea("Kept visible text")
        let before = reader.board.changeCount
        reader.find(.showFindPanel)
        try host.typePrintableASCII("314159")
        try host.pressKey(.return)
        try #require(try text.isFocused)
        #expect(try text.textSelection.text == "314159")
        #expect(reader.board.changeCount == before)
        reader.window.textView.copy(nil)
        #expect(reader.board.string(forType: .string) == "314159")
        reader.find(.showFindPanel)
        try host.typePrintableASCII("absent")
        #expect(try host.searchField("Find in kept text").atLookup.value == "absent")
        try host.button("Previous").press(requiringCenterHit: true)
        _ = try host.staticText("No matches")
        try host.pressKey(.escape)
        #expect(try text.isFocused)
        #expect(try host.textArea("Kept visible text").atLookup.value == value)
    }

    @Test
    func hostedFindFeedbackInNarrowSplit() async throws {
        let fixture = try HostedTerminal()
        defer { fixture.close() }
        let right = try await fixture.split()
        try fixture.host.resize(to: NSSize(width: 260, height: 450))
        let field = try fixture.openFind()
        try fixture.host.typePrintableASCII("z")
        #expect(try fixture.left.element.geometry.frame.maxX < field.geometry.frame.minX)
        _ = try fixture.host.staticText("No matches")
        try fixture.switchToLeft()
        try await fixture.submit("audit-focus", to: fixture.left, expecting: ["audit-focus"])
        fixture.expectReplies([], in: right)
        #expect(try fixture.host.searchField("Find in Terminal").atLookup.value == "z")
    }
}
