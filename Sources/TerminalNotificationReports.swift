// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Dispatch
import Foundation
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

struct TerminalNotice: Sendable {
    static let paneKey = "paneID"
    private static let terminalTokenKey = "terminalToken"

    let id: UUID
    let paneID: UUID
    let title: String
    let body: String
    let terminalToken: UUID?

    init(paneID: UUID, title: String, body: String, terminalToken: UUID? = nil) {
        id = UUID()
        self.paneID = paneID
        self.title = title
        self.body = body
        self.terminalToken = terminalToken
    }

    var metadata: [String: String] {
        var info = [Self.paneKey: paneID.uuidString]
        info[Self.terminalTokenKey] = terminalToken?.uuidString
        return info
    }

    static func terminalMessageSource(in metadata: [AnyHashable: Any]) -> (
        paneID: UUID, token: UUID
    )? {
        guard let paneID = metadata[paneKey] as? String, let pane = UUID(uuidString: paneID),
            let tokenValue = metadata[terminalTokenKey] as? String,
            let token = UUID(uuidString: tokenValue)
        else { return nil }
        return (pane, token)
    }
}
