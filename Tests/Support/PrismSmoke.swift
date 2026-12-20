// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MoonRabbit

extension TerminalWindowController {
    var prism: PrismTerminalView {
        guard let view = terminalView as? PrismTerminalView else {
            preconditionFailure("Agent workflows must run in Moon Prism")
        }
        return view
    }
}

extension PrismTerminalView {
    var smokeSession: PrismSession {
        guard let session = fileSession else { preconditionFailure("Missing pane session") }
        return session
    }

    var sessionStatuses: [ProgramStatus] { smokeSession.attention.statuses }

    func sendText(_ text: String) {
        #expect(smokeSession.send(Array(text.utf8)))
    }
}
