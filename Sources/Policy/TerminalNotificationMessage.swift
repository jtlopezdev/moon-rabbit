// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

struct TerminalNotificationMessage: Equatable, Sendable {
    static let payloadLimit = 2048
    static let pendingLimitPerStage = 8
    let title: String
    let body: String

    static func hasCapacity(pending: Int) -> Bool {
        pending < pendingLimitPerStage
    }

    static func decode(code: Int, payload: [UInt8]) -> Self? {
        guard payload.count <= payloadLimit, let text = String(bytes: payload, encoding: .utf8)
        else { return nil }
        switch code {
        case 9:
            guard !isConEmuCommand(text) else { return nil }
            return Self(title: "", body: text)
        case 777:
            return decodeTitledMessage(text)
        default:
            return nil
        }
    }

    private static func decodeTitledMessage(_ text: String) -> Self? {
        let fields = text.unicodeScalars.split(
            separator: ";", maxSplits: 2, omittingEmptySubsequences: false)
        guard fields.count == 3, fields[0].elementsEqual("notify".unicodeScalars) else {
            return nil
        }
        return Self(title: String(fields[1]), body: String(fields[2]))
    }

    private static func isConEmuCommand(_ text: String) -> Bool {
        // Progress clear, wait for input, xterm emulation, and prompt marking can omit parameters.
        if ["4", "5", "10", "12"].contains(text) { return true }
        guard let separator = text.utf8.firstIndex(of: 0x3B) else { return false }
        let prefix = text.utf8[..<separator]
        return !prefix.isEmpty && prefix.allSatisfy { (0x30...0x39).contains($0) }
    }

    init?(title: String, body: String, promoteBody: Bool = false) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty || !body.isEmpty else { return nil }
        if title.isEmpty && promoteBody {
            self.title = body
            self.body = ""
        } else {
            self.title = title.isEmpty ? "Terminal" : title
            self.body = body
        }
    }
}
