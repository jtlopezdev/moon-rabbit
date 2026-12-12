// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Dispatch
import Synchronization

final class TerminalNotificationReports: Sendable {
    static let codes: Set<Int> = [9, 777, 99]
    static let payloadPrefixLimit = max(
        TerminalNotificationMessage.payloadLimit, KittyNotificationFragment.payloadPrefixLimit)
    private let kitty = Mutex(KittyNotificationAssembly())
    private let slots = DispatchSemaphore(value: TerminalNotificationMessage.pendingLimitPerStage)
    private let deliver: @MainActor @Sendable (TerminalNotificationMessage) -> Void

    init(deliver: @escaping @MainActor @Sendable (TerminalNotificationMessage) -> Void) {
        self.deliver = deliver
    }

    func receive(code: Int, payload: [UInt8]) {
        // Always assemble Kitty fragments. Only complete messages compete for a main-queue slot.
        guard let message = decode(code: code, payload: payload),
            slots.wait(timeout: .now()) == .success
        else { return }
        DispatchQueue.main.async { [slots, deliver] in
            defer { slots.signal() }
            deliver(message)
        }
    }

    private func decode(code: Int, payload: [UInt8]) -> TerminalNotificationMessage? {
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
