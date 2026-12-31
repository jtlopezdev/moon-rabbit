// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting
import SwiftTerm

@testable import MoonRabbit

/// Keep the legacy terminal, PTY and title callbacks, without launching the application delegate.
@MainActor
struct HostedSwiftTerm {
    private let controller: TerminalWindowController
    private let mount: AppKitHost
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
        let session = SwiftTermSession(
            frame: TerminalWindow.defaultContentRect, clipboardPasteboard: privatePasteboard())
        controller = TerminalWindowController(session: session)
        let window = try controller.scopedWindow()
        mount = try AppKitHost(window: window).checkingIsolation()
        try #require(window.makeFirstResponder(session.terminal))
        recipient = try mount.byRole(.textArea).exactlyOne()
        try #require(try recipient.isFocused)
        session.launch(plan)
    }
}
