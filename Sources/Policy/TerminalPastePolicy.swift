// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

enum TerminalPastePolicy {
    static let inputByteLimit = 1_048_576
    private static let opening = "\u{1b}[200~"
    private static let closing = "\u{1b}[201~"
    static let framingBytes = opening.utf8.count + closing.utf8.count

    static func additionalApproval(for text: String) -> (bracketed: Bool, unbracketed: Bool) {
        (bracketed: false, unbracketed: text.utf8.contains(0x0d))
    }

    // Check the payload after normalizing line endings, before adding trusted delimiters.
    // Never admit an embedded escape, even if the user approves a multiline paste.
    static func prepare(_ text: String, bracketed: Bool, controls: Set<UInt8>)
        -> (bytes: [UInt8], needsApproval: Bool)?
    {
        guard !text.isEmpty, text.unicodeScalars.allSatisfy(allowed) else { return nil }
        let payload =
            bracketed
            ? text
            : text.replacingOccurrences(of: "\r\n", with: "\r")
                .replacingOccurrences(of: "\n", with: "\r")
        guard controls.isDisjoint(with: payload.utf8) else { return nil }
        if bracketed {
            return (Array((opening + payload + closing).utf8), false)
        }
        return (Array(payload.utf8), additionalApproval(for: payload).unbracketed)
    }

    private static func allowed(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case "\t", "\n", "\r": true
        default: scalar.properties.generalCategory != .control
        }
    }
}
