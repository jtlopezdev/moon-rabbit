// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting

@testable import MoonRabbit

/// Exercise the production terminal, PTY and title callbacks, without launching the application delegate.
@MainActor
struct HostedPrism {
    private let controller: TerminalWindowController
    private let mount: AppKitHost
    private let recipient: Element
    var terminal: PrismTerminalView { controller.terminal }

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
        let session = PrismSession(
            frame: TerminalWindow.defaultContentRect, clipboardPasteboard: privatePasteboard())
        session.terminal.findPasteboard = privatePasteboard()
        controller = TerminalWindowController(session: session)
        let window = try controller.scopedWindow()
        mount = try AppKitHost(window: window).checkingIsolation()
        try #require(window.makeFirstResponder(session.terminal))
        recipient = try mount.byRole(.textArea, name: "Terminal").exactlyOne()
        try #require(try recipient.isFocused)
        session.launch(plan)
    }
}
