// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import SwiftTerm
import Testing

@testable import MoonRabbit

/// Keep the legacy terminal, PTY and title callbacks, without launching the application delegate.
@MainActor
struct HostedSwiftTerm {
    private let controller: TerminalWindowController
    private let mount: AppKitHost
    private let board: NSPasteboard
    private let recipient: Element
    var terminal: LocalProcessTerminalView { controller.terminal }

    // SwiftTerm's AX text area reports disabled even while its native view accepts keys.
    // Check the original recipient before each local event and verify the shell's reply.
    var host: AppKitHost {
        get throws {
            try #require(terminal.window?.firstResponder === terminal)
            try #require(try recipient.isFocused)
            return mount
        }
    }

    init(_ script: String) throws { try self.init(plan: shellFixture(script)) }

    init(plan: ShellLaunchPlan) throws {
        let clipboard = NSPasteboard.withUniqueName()
        let session = SwiftTermSession(
            frame: TerminalWindow.defaultContentRect, clipboardPasteboard: clipboard)
        let owner = TerminalWindowController(session: session)
        do {
            let window = try #require(owner.window)
            let host = try AppKitHost(window: window)
            try #require(window.makeFirstResponder(session.terminal))
            recipient = try host.byRole(.textArea).exactlyOne()
            try #require(try recipient.isFocused)
            mount = host
            controller = owner
            board = clipboard
            session.launch(plan)
        } catch {
            owner.closeSession()
            owner.window?.close()
            clipboard.releaseGlobally()
            throw error
        }
    }

    func close() {
        #expect(throws: Never.self) { try mount.checkIsolation() }
        mount.close()
        controller.window?.close()
        board.releaseGlobally()
    }
}
