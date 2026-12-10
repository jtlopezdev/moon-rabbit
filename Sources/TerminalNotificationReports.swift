// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Synchronization

final class TerminalNotificationReports: Sendable {
    static let codes: Set<Int> = [9, 777, 99]
    static let payloadPrefixLimit = max(
        TerminalNotificationMessage.payloadLimit, KittyNotificationFragment.payloadPrefixLimit)
    private let kitty = Mutex(KittyNotificationAssembly())

    func receive(code: Int, payload: [UInt8]) -> TerminalNotificationMessage? {
        guard code == 99 else {
            return TerminalNotificationMessage.decode(code: code, payload: payload)
        }
        return kitty.withLock { state in
            let result = state.receiving(payload)
            state = result.state
            return result.message
        }
    }
}
