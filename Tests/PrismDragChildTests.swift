// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    enum DragOrder: CaseIterable {
        case beforeRelease, queued, copyWhilePending
    }

    @Test(arguments: DragOrder.allCases)
    func prismDragFollowsPresentedChildOutput(_ order: DragOrder) async throws {
        let fixture = try PrismDragFixture()
        defer { fixture.close() }
        let app = AppFixture(
            unlaunched: TerminalApplicationDelegate(
                launchPlan: shellFixture(""), defaults: AppFixture.isolatedDefaults(),
                makeSession: startupSession))
        defer { app.close() }
        NSApp.mainMenu = app.delegate.makeMenu(windowMenu: app.delegate.makeWindowMenu())
        try await activateTestWindow(fixture.window)
        try await fixture.startChild()
        try fixture.trackChild(order)
        let pending = order == .copyWhilePending
        if pending { try fixture.copyTwice(in: app) }
        try await fixture.drainOutput()
        if pending {
            fixture.expectBoard("ID42", writes: 2)
        } else {
            try fixture.rejectCopy(in: app)
        }
        try await fixture.finishChild(paste: pending, in: app)
    }
}

extension PrismDragFixture {
    private var childPlan: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty raw -echo || exit 1
            need() {
                actual=$(/bin/dd bs=1 count="${#1}" 2>/dev/null; printf .)
                [ "$actual" = "$1." ] || exit 2
            }
            printf '\033[?1049hBuild A\r\nID42 test\r\nclock 01\033[?1h'
            need G
            printf '\033[HBuild B\r\nID88 test\r\nclock 02\033[5n'
            need "$(printf '\033[0n')"
            printf '\033[?2004h'
            lead=$(/bin/dd bs=1 count=1 2>/dev/null)
            if [ "$lead" = '!' ]; then
                printf '\033[?1049lMISS'
            else
                [ "$lead" = "$(printf '\033')" ] || exit 3
                need "$(printf '[200~ID42\033[201~')"
                printf '\033[?1049lGOT-ID42'
            fi
            need "$(printf '\r\r')"
            printf ' KEYS-OK'
            """#)
    }

    fileprivate func startChild() async throws {
        session.launch(childPlan)
        try await waitFor("Build A") {
            session.machine.applicationCursor && view.string.contains("clock 01")
        }
    }

    fileprivate func trackChild(_ order: TerminalWindowTests.DragOrder) throws {
        var released = false
        try window.drag(view) { type in
            guard type == .leftMouseUp else { return }
            released = true
            expectSelection("ID42")
            #expect(session.send([71]))
            // Keep the main queue pending until the child has received the
            // status reply and the parser has accepted its next mode change.
            let deadline = ContinuousClock.now + .seconds(4)
            while !session.bracketedPaste && ContinuousClock.now < deadline { usleep(100) }
            #expect(session.bracketedPaste && !session.machine.bracketedPaste)
            expectSelection("ID42")
            if order == .beforeRelease { session.render() }
            expectSelection(order == .beforeRelease ? nil : "ID42")
            expectBoard()
        }
        try #require(released)
        expectSelection(order == .beforeRelease ? nil : "ID42")
        expectBoard()
    }

    fileprivate func drainOutput() async throws {
        try await waitFor("Build B") {
            session.machine.bracketedPaste && view.string.contains("clock 02")
        }
        await drainTerminalCallbacks()
        #expect(view.string.hasPrefix("Build B\nID88 test"))
        expectSelection(nil)
    }

    private func checkMenu(enabled: Bool) throws -> NSMenuItem {
        let edit = try #require(NSApp.mainMenu?.item(withTitle: "Edit")?.submenu)
        edit.update()
        let copy = try #require(edit.item(withTitle: "Copy"))
        let action = try #require(copy.action)
        try #require(NSApp.keyWindow === window && window.isVisible)
        try #require(window.firstResponder === view && copy.target == nil)
        try #require(NSApp.target(forAction: action, to: nil, from: copy) as? NSView === view)
        #expect(window.accessibilityFocusedUIElement as? NSView === view)
        #expect(copy.isEnabled == enabled)
        #expect(copy.isAccessibilityEnabled() == enabled)
        return copy
    }

    fileprivate func copyTwice(in app: AppFixture) throws {
        _ = try checkMenu(enabled: true)
        expectBoard()
        for count in 1...2 {
            try app.press("c", keyCode: 8, in: window)
            expectSelection("ID42")
            expectBoard("ID42", writes: count)
        }
    }

    fileprivate func rejectCopy(in app: AppFixture) throws {
        expectBoard()
        let copy = try checkMenu(enabled: false)
        let key = try app.keyEvent("c", keyCode: 8, in: window, modifiers: .command)
        NSApp.sendEvent(key)
        expectBoard()
        view.copy(copy)
        expectBoard()
        expectSelection(nil)
    }

    fileprivate func finishChild(paste: Bool, in app: AppFixture) async throws {
        try #require(window.firstResponder === view)
        if paste {
            try #require(board.string(forType: .string) == "ID42")
            try app.press("v", keyCode: 9, in: window)
        } else {
            try #require(session.send([33]))
        }
        let receipt = paste ? "GOT-ID42" : "MISS"
        try await waitFor("child receipt") { view.string.contains(receipt) }
        for _ in 0..<2 { try app.type("\r", keyCode: 36, in: view) }
        try await waitFor("child exit") { session.machine.phase != .running }
        #expect(session.machine.phase == .ended(.exited(0)))
        #expect(view.string.contains(receipt + " KEYS-OK"))
        expectBoard(paste ? "ID42" : "sentinel", writes: paste ? 2 : 0)
    }
}
