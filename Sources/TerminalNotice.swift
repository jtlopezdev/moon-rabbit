// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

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
