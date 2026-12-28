// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

extension TerminalHostedAccessibilityTests {
    @Test
    func hostedCloseDecision() throws {
        let alert = TerminalCloseConfirmation.makeAlert(for: .close)
        alert.layout()
        let panel = try PreparedWindow(alert.window)
        defer { panel.host.close() }
        _ = try panel.host.staticText("Close this terminal?")
        _ = try panel.host.staticText("A command may still be running in this session.")
        _ = try panel.host.button("Cancel")
        _ = try panel.host.button("Close")
        let buttons = try panel.buttons(in: alert)
        try #require(buttons.map(\.title) == ["Cancel", "Close"])
        #expect(buttons.allSatisfy { $0.enabled })
        #expect(buttons[0].key == "\u{1B}")
        #expect(!buttons[0].destructive)
        #expect(buttons[1].destructive && !buttons[1].isDefault)
    }

    @Test(arguments: [false, true])
    func hostedFileDestination(long: Bool) throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        let links = PrismLinks(session: session)
        let prefix = long ? String(repeating: "WWWW-WWWW/", count: 60) : ""
        let path = "/tmp/" + prefix + "🐇.txt"
        let alert = links.confirmation(for: URL(fileURLWithPath: path))
        alert.layout()
        let panel = try PreparedWindow(alert.window)
        defer { panel.host.close() }
        _ = try panel.host.staticText("Open this local file?")
        _ = try panel.host.staticText("Resolved using the shell’s current folder.")
        let buttons = try panel.buttons(in: alert)
        try #require(buttons.map(\.title) == ["Cancel", "Open File"])
        #expect(buttons.allSatisfy { $0.enabled })
        #expect(buttons[0].key == "\r" && buttons[0].isDefault)
        #expect(buttons[1].key.isEmpty && !buttons[1].isDefault)
        if long {
            try checkScroll(in: alert, path: path)
        } else {
            _ = try panel.host.staticText(path)
        }
    }

    private func checkScroll(in alert: NSAlert, path: String) throws {
        // An unpresented alert has no window number. Borrow its real accessory in a
        // nondeferred window so AppKit can construct the keyboard events.
        let scroll = try #require(alert.accessoryView as? NSScrollView)
        let text = try #require(scroll.documentView as? NSTextView)
        alert.accessoryView = nil
        scroll.removeFromSuperview()
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: scroll.frame.size), styleMask: .borderless,
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = scroll
        scroll.layoutSubtreeIfNeeded()
        let panel = try PreparedWindow(window)
        defer { panel.host.close() }
        try panel.focusForReading(text)
        for edge in [PreparedWindow.Edge.beginning, .end, .beginning] {
            let page = try panel.navigate(edge, in: text)
            #expect(page.document.height > page.visible.height)
            #expect(page.visible.minX == 0)
            #expect(
                edge == .end ? page.visible.maxY >= page.document.maxY - 1 : page.visible.minY == 0)
            #expect(try panel.host.textArea("File path").atLookup.value == path)
        }
    }

    @Test
    func hostedActivityExport() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let report = TerminalActivityReport(events: [
            .init(sequence: 1, action: .keepVisibleText, outcome: .retained, microseconds: 17)
        ])
        let sheet = ActivitySheet(report: report, paused: false, pasteboard: board)
        let panel = try PreparedWindow(sheet)
        defer { panel.host.close() }
        let before = HostedPasteboardState(board)
        let value = try #require(try panel.host.textArea("Engine activity snapshot").atLookup.value)
        #expect(value.contains("keepVisibleText") && value.contains("retained"))
        #expect(HostedPasteboardState(board) == before)
        try panel.host.button("Copy Events").press(requiringCenterHit: true)
        _ = try panel.host.staticText("Events copied as tab-separated text.")
        #expect(
            board.string(forType: .string)
                == "sequence\taction\toutcome\tduration_us\n1\tkeepVisibleText\tretained\t17")
    }

    @Test(arguments: ["Pause Recording", "Resume Recording", "Clear Events", "Done"])
    func hostedActivityRequest(_ title: String) throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        var replies: [NSApplication.ModalResponse] = []
        let sheet = ActivitySheet(
            report: .init(events: []), paused: title == "Resume Recording", pasteboard: board
        ) { _, response in replies.append(response) }
        let panel = try PreparedWindow(sheet)
        defer { panel.host.close() }
        let content = try #require(sheet.contentView)
        let button = try #require(alertButton(title, in: content))
        let state = try panel.snapshot(of: button)
        #expect(state.isDefault == (title == "Done"))
        #expect(state.destructive == (title == "Clear Events"))
        let copy = try #require(alertButton("Copy Events", in: content))
        #expect(try !panel.snapshot(of: copy).enabled)
        #expect(
            try panel.host.textArea("Engine activity snapshot").atLookup.value
                == "No recorded events.")
        #expect(replies.isEmpty)
        try panel.host.button(title).press(requiringCenterHit: true)
        #expect(replies == [expectedResponse(for: title)])
    }

    private func expectedResponse(for title: String) -> NSApplication.ModalResponse {
        switch title {
        case "Done": .cancel
        case "Clear Events": .alertThirdButtonReturn
        default: .alertSecondButtonReturn
        }
    }
}
