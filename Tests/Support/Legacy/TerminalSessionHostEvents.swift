// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftTerm

@testable import MoonRabbit

struct TerminalSessionHostEvents: TerminalHostEventReceiver {
    let targets: TerminalInputTargets
    let attention: any TerminalHostEventReceiver

    // SwiftTerm releases the receiver storage lock before delivery but still holds
    // the terminal lock. Calling the terminal or its view here would reacquire it.
    func receive(_ event: TerminalHostEvent) -> Bool {
        // Return can change the reader without a new process. Revoke pending input
        // synchronously, even when attention has nothing to refresh.
        if case .userInput = event { targets.invalidate() }
        return attention.receive(event)
    }
}

// Keep SwiftTerm's built-in status store inactive after an explicit close.
struct DiscardingTerminalHostEvents: TerminalHostEventReceiver {
    func receive(_: TerminalHostEvent) -> Bool { false }
}
